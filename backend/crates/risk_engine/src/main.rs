use common::db::init_db;
use common::models::{Position, Symbol, Tick};
use common::redis_client::init_redis;
use redis::AsyncCommands;
use rust_decimal::Decimal;
use sqlx::{PgPool, Postgres, Row, Transaction};
use std::collections::HashMap;
use std::time::Duration;
use tokio::time::sleep;
use tracing::{error, info, warn};
use tracing_subscriber::{fmt, prelude::*, EnvFilter};

const STOP_OUT_THRESHOLD: Decimal = Decimal::from_parts(30, 0, 0, false, 0); // 30%

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    // 1. Initialize logging
    tracing_subscriber::registry()
        .with(fmt::layer())
        .with(EnvFilter::from_default_env())
        .init();

    info!("Starting Risk Engine...");

    // 2. Connect DB and Redis
    let db_pool = init_db().await?;
    let redis_client = init_redis()?;
    let mut redis_conn = redis_client.get_multiplexed_tokio_connection().await?;

    info!("Risk Engine running. Monitoring margin levels...");

    loop {
        if let Err(e) = check_accounts_margin(&db_pool, &redis_client).await {
            error!("Error during margin check cycle: {:?}", e);
        }
        sleep(Duration::from_millis(1000)).await;
    }
}

async fn check_accounts_margin(
    db_pool: &PgPool,
    redis_client: &redis::Client,
) -> Result<(), Box<dyn std::error::Error>> {
    let mut redis_conn = redis_client.get_multiplexed_tokio_connection().await?;

    // 1. Find all accounts with open positions
    let active_accounts: Vec<i32> = sqlx::query_scalar(
        "SELECT DISTINCT account_id FROM positions"
    )
    .fetch_all(db_pool)
    .await?;

    if active_accounts.is_empty() {
        return Ok(());
    }

    // 2. Load symbols and contract sizes
    let db_symbols: Vec<Symbol> = sqlx::query_as::<_, Symbol>("SELECT * FROM symbols")
        .fetch_all(db_pool)
        .await?;
    
    let symbol_map: HashMap<String, Symbol> = db_symbols
        .into_iter()
        .map(|s| (s.name.clone(), s))
        .collect();

    // 3. Evaluate each account
    for account_id in active_accounts {
        let mut tx = db_pool.begin().await?;

        let account_row = sqlx::query(
            "SELECT balance, leverage FROM trading_accounts WHERE id = $1 FOR UPDATE"
        )
        .bind(account_id)
        .fetch_one(&mut *tx)
        .await?;
        let account_balance: Decimal = account_row.get("balance");
        let account_leverage: i32 = account_row.get("leverage");

        let positions: Vec<Position> = sqlx::query_as::<_, Position>(
            "SELECT * FROM positions WHERE account_id = $1"
        )
        .bind(account_id)
        .fetch_all(&mut *tx)
        .await?;

        if positions.is_empty() {
            tx.commit().await?;
            continue;
        }

        // Fetch live prices for positions
        let mut total_margin = Decimal::ZERO;
        let mut total_pl = Decimal::ZERO;
        let mut position_valuations = Vec::new(); // Store position alongside its floating loss/profit and closing price

        for pos in &positions {
            let symbol_info = match symbol_map.get(&pos.symbol) {
                Some(s) => s,
                None => continue,
            };

            // Get live tick
            let tick_data: Option<String> = redis_conn.get(format!("tick:{}", pos.symbol)).await?;
            let tick: Tick = match tick_data {
                Some(data) => serde_json::from_str(&data)?,
                None => continue,
            };

            // Margin = (Lots * Contract Size * Open Price) / Leverage
            let margin = (pos.volume * symbol_info.contract_size * pos.open_price) / Decimal::from(account_leverage);
            total_margin += margin;

            // Floating P&L and target closing price
            // BUY closed at BID, SELL closed at ASK
            let close_price = if pos.position_type == "BUY" {
                tick.bid
            } else {
                tick.ask
            };

            let pl = if pos.position_type == "BUY" {
                (close_price - pos.open_price) * symbol_info.contract_size * pos.volume
            } else {
                (pos.open_price - close_price) * symbol_info.contract_size * pos.volume
            };

            total_pl += pl;
            position_valuations.push((pos.clone(), pl, close_price));
        }

        if total_margin == Decimal::ZERO {
            tx.commit().await?;
            continue;
        }

        // Equity = Balance + Floating P&L
        let equity = account_balance + total_pl;
        // Margin Level = (Equity / Margin) * 100
        let margin_level = (equity / total_margin) * Decimal::from(100);

        // Check if Stop Out condition met
        if margin_level <= STOP_OUT_THRESHOLD {
            warn!(
                "STOP OUT TRIGGERED! Account: {}, Equity: {}, Margin: {}, Margin Level: {}%",
                account_id, equity, total_margin, margin_level
            );

            // Find the position with the highest floating loss (most negative P&L)
            position_valuations.sort_by(|a, b| a.1.cmp(&b.1));
            if let Some((worst_position, pl, close_price)) = position_valuations.first() {
                // Execute Stop Out Close
                execute_stop_out_close(&mut tx, worst_position, *pl, *close_price, redis_client).await?;
            }
        }

        tx.commit().await?;
    }

    Ok(())
}

async fn execute_stop_out_close(
    tx: &mut Transaction<'_, Postgres>,
    pos: &Position,
    realized_pl: Decimal,
    close_price: Decimal,
    redis_client: &redis::Client,
) -> Result<(), Box<dyn std::error::Error>> {
    let mut redis_conn = redis_client.get_multiplexed_tokio_connection().await?;
    
    info!(
        "Stop out: Closing position ID {} on Account {} for symbol {}, realized P&L: {}",
        pos.id, pos.account_id, pos.symbol, realized_pl
    );

    // 1. Update account balance (realized P&L)
    sqlx::query(
        "UPDATE trading_accounts SET balance = balance + $1 WHERE id = $2"
    )
    .bind(realized_pl)
    .bind(pos.account_id)
    .execute(&mut **tx)
    .await?;

    // 2. Remove position from active positions
    sqlx::query(
        "DELETE FROM positions WHERE id = $1"
    )
    .bind(pos.id)
    .execute(&mut **tx)
    .await?;

    // 3. Mark original order as closed with the exit price
    sqlx::query(
        "UPDATE orders SET status = 'CLOSED', trigger_price = $1, filled_at = NOW() WHERE id = $2"
    )
    .bind(close_price)
    .bind(pos.order_id)
    .execute(&mut **tx)
    .await?;

    // 4. Create transaction log
    let comment = format!(
        "Stop Out: Closed position ID {}, open at {}, closed at {}, loss: {}",
        pos.id, pos.open_price, close_price, realized_pl
    );
    sqlx::query(
        "INSERT INTO transactions (account_id, transaction_type, amount, comment) VALUES ($1, 'CORRECTION', $2, $3)"
    )
    .bind(pos.account_id)
    .bind(realized_pl)
    .bind(&comment)
    .execute(&mut **tx)
    .await?;

    // 5. Broadcast Stop Out via Redis channel
    let update_msg = serde_json::json!({
        "event": "stop_out_closed",
        "position_id": pos.id,
        "account_id": pos.account_id,
        "symbol": pos.symbol,
        "realized_pl": realized_pl,
        "close_price": close_price
    });
    let _: () = redis_conn.publish("trade_updates", update_msg.to_string()).await?;

    Ok(())
}
