use common::db::init_db;
use common::models::{Order, Position, Symbol, Tick, TradeRequest};
use common::redis_client::init_redis;
use redis::AsyncCommands;
use rust_decimal::Decimal;
use sqlx::{PgPool, Postgres, Row, Transaction};
use std::collections::HashMap;
use std::time::Duration;
use tracing::{error, info};
use tracing_subscriber::{fmt, prelude::*, EnvFilter};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    // 1. Initialize logging
    tracing_subscriber::registry()
        .with(fmt::layer())
        .with(EnvFilter::from_default_env())
        .init();

    info!("Starting Matching Engine...");

    // 2. Connect DB and Redis
    let db_pool = init_db().await?;
    let redis_client = init_redis()?;
    let mut redis_conn = redis_client.get_multiplexed_tokio_connection().await?;

    info!("Matching Engine waiting for trade requests...");

    loop {
        // Block-pop from "trade_queue" list
        // BLPOP returns: (Key, Value)
        let pop_res: Option<(String, String)> = redis_conn.blpop("trade_queue", 0.0).await.unwrap_or(None);

        if let Some((_, order_id_str)) = pop_res {
            let order_id: i64 = match order_id_str.parse() {
                Ok(id) => id,
                Err(e) => {
                    error!("Failed to parse order ID: {}", e);
                    continue;
                }
            };

            info!("Processing order ID: {}", order_id);

            if let Err(e) = process_order(order_id, &db_pool, &redis_client).await {
                error!("Error processing order {}: {:?}", order_id, e);
            }
        }
    }
}

async fn process_order(
    order_id: i64,
    db_pool: &PgPool,
    redis_client: &redis::Client,
) -> Result<(), Box<dyn std::error::Error>> {
    let mut redis_conn = redis_client.get_multiplexed_tokio_connection().await?;

    // Start a DB transaction to ensure atomicity
    let mut tx = db_pool.begin().await?;

    // 1. Retrieve the order from the DB
    let order: Option<Order> = sqlx::query_as::<_, Order>(
        "SELECT * FROM orders WHERE id = $1 AND status = 'PENDING' FOR UPDATE"
    )
    .fetch_optional(&mut *tx)
    .await?;

    let order = match order {
        Some(o) => o,
        None => {
            info!("Order {} already processed or not found.", order_id);
            return Ok(());
        }
    };

    // 2. Fetch the symbol details
    let symbol: Symbol = sqlx::query_as::<_, Symbol>(
        "SELECT * FROM symbols WHERE name = $1"
    )
    .bind(&order.symbol)
    .fetch_one(&mut *tx)
    .await?;

    // 3. Fetch latest live price from Redis
    let tick_data: Option<String> = redis_conn.get(format!("tick:{}", order.symbol)).await?;
    let tick: Tick = match tick_data {
        Some(data) => serde_json::from_str(&data)?,
        None => {
            // Reject order if no live price feed is available
            reject_order(&mut tx, order.id, "No price feed").await?;
            tx.commit().await?;
            return Ok(());
        }
    };

    // Determine target execution price
    // BUY orders execute at the ASK price.
    // SELL orders execute at the BID price.
    let execution_price = if order.order_type == "BUY" {
        tick.ask
    } else {
        tick.bid
    };

    // 4. Calculate account equity and current margin usage
    let account_id = order.account_id;
    let account_row = sqlx::query(
        "SELECT balance, leverage FROM trading_accounts WHERE id = $1 FOR UPDATE"
    )
    .bind(account_id)
    .fetch_one(&mut *tx)
    .await?;
    let account_balance: Decimal = account_row.get("balance");
    let account_leverage: i32 = account_row.get("leverage");

    // Fetch all open positions for this account to compute floating P&L and total margin
    let open_positions: Vec<Position> = sqlx::query_as::<_, Position>(
        "SELECT * FROM positions WHERE account_id = $1"
    )
    .bind(account_id)
    .fetch_all(&mut *tx)
    .await?;

    // Map of active symbols to get current prices for open positions
    let mut symbols_needed = std::collections::HashSet::new();
    for pos in &open_positions {
        symbols_needed.insert(pos.symbol.clone());
    }

    let mut symbol_prices = HashMap::new();
    for sym in symbols_needed {
        let t_data: Option<String> = redis_conn.get(format!("tick:{}", sym)).await?;
        if let Some(data) = t_data {
            if let Ok(t) = serde_json::from_str::<Tick>(&data) {
                symbol_prices.insert(sym, t);
            }
        }
    }

    // Retrieve contract sizes
    let db_symbols: Vec<Symbol> = sqlx::query_as::<_, Symbol>("SELECT * FROM symbols")
        .fetch_all(&mut *tx)
        .await?;
    let contract_sizes: HashMap<String, Decimal> = db_symbols
        .into_iter()
        .map(|s| (s.name, s.contract_size))
        .collect();

    // Calculate current Total Margin and Floating P&L of all open positions
    let mut total_margin = Decimal::ZERO;
    let mut total_pl = Decimal::ZERO;

    for pos in &open_positions {
        let size = contract_sizes.get(&pos.symbol).cloned().unwrap_or(Decimal::from(100000));
        
        // Margin = (Lots * Contract Size * Open Price) / Leverage
        let pos_margin = (pos.volume * size * pos.open_price) / Decimal::from(account_leverage);
        total_margin += pos_margin;

        // Floating P&L
        if let Some(t) = symbol_prices.get(&pos.symbol) {
            let pl = if pos.position_type == "BUY" {
                (t.bid - pos.open_price) * size * pos.volume
            } else {
                (pos.open_price - t.ask) * size * pos.volume
            };
            total_pl += pl;
        }
    }

    // Equity = Balance + Floating P&L
    let current_equity = account_balance + total_pl;
    let free_margin = current_equity - total_margin;

    // 5. Calculate required margin for the NEW order
    let new_order_margin = (order.volume * symbol.contract_size * execution_price) / Decimal::from(account_leverage);

    info!(
        "Acc: {}, Equity: {}, Total Margin: {}, Free Margin: {}, New Margin Req: {}",
        account_id, current_equity, total_margin, free_margin, new_order_margin
    );

    // Verify if free margin is enough
    if free_margin < new_order_margin {
        reject_order(&mut tx, order.id, "Insufficient Margin").await?;
        tx.commit().await?;
        
        // Broadcast reject
        let update_msg = serde_json::json!({
            "event": "order_rejected",
            "order_id": order.id,
            "account_id": account_id,
            "reason": "Insufficient Margin"
        });
        let _: () = redis_conn.publish("trade_updates", update_msg.to_string()).await?;
        return Ok(());
    }

    // 6. Execute Order & Create Position
    sqlx::query(
        "UPDATE orders SET status = 'FILLED', trigger_price = $1, filled_at = NOW() WHERE id = $2"
    )
    .bind(execution_price)
    .bind(order.id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        "INSERT INTO positions (order_id, account_id, symbol, position_type, volume, open_price, sl, tp) 
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)"
    )
    .bind(order.id)
    .bind(account_id)
    .bind(&order.symbol)
    .bind(&order.order_type)
    .bind(order.volume)
    .bind(execution_price)
    .bind(order.stop_loss)
    .bind(order.take_profit)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    info!("Successfully filled order {} at {}", order.id, execution_price);

    // Broadcast update via Redis channel
    let update_msg = serde_json::json!({
        "event": "order_filled",
        "order_id": order.id,
        "account_id": account_id,
        "symbol": order.symbol,
        "type": order.order_type,
        "volume": order.volume,
        "price": execution_price
    });
    let _: () = redis_conn.publish("trade_updates", update_msg.to_string()).await?;

    Ok(())
}

async fn reject_order(
    tx: &mut Transaction<'_, Postgres>,
    order_id: i64,
    reason: &str,
) -> Result<(), sqlx::Error> {
    info!("Rejecting order {}: {}", order_id, reason);
    sqlx::query(
        "UPDATE orders SET status = 'REJECTED' WHERE id = $1"
    )
    .bind(order_id)
    .execute(&mut **tx)
    .await?;
    Ok(())
}
