use common::db::init_db;
use common::models::{Symbol, Tick};
use common::redis_client::init_redis;
use futures_util::{SinkExt, StreamExt};
use rand::Rng;
use redis::AsyncCommands;
use rust_decimal::prelude::ToPrimitive;
use rust_decimal::Decimal;
use std::collections::HashMap;
use std::str::FromStr;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::RwLock;
use tokio::time::sleep;
use tracing::{error, info};
use tracing_subscriber::{fmt, prelude::*, EnvFilter};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    // 1. Initialize logging
    tracing_subscriber::registry()
        .with(fmt::layer())
        .with(EnvFilter::from_default_env())
        .init();

    info!("Starting Resilient Feed Handler Service with Twelve Data Hybrid Engine...");

    // Load environment variables from .env
    dotenvy::dotenv().ok();
    let twelvedata_api_key = std::env::var("TWELVEDATA_API_KEY")
        .unwrap_or_else(|_| "YOUR_API_KEY_HERE".to_string());

    if twelvedata_api_key == "YOUR_API_KEY_HERE" || twelvedata_api_key.is_empty() {
        error!("==========================================================================");
        error!("WARNING: TWELVEDATA_API_KEY is not set in backend/.env!");
        error!("WebSocket connection to Twelve Data will fail.");
        error!("Please sign up at https://twelvedata.com to get a free API Key,");
        error!("and set it in your backend/.env file: TWELVEDATA_API_KEY=your_key_here");
        error!("==========================================================================");
    }

    // 2. Initialize Database & Redis
    let db_pool = init_db().await?;
    let redis_client = init_redis()?;
    let mut redis_conn = redis_client.get_multiplexed_tokio_connection().await?;

    // 3. Fetch active symbols from database
    let db_symbols: Vec<Symbol> = sqlx::query_as::<_, Symbol>("SELECT * FROM symbols WHERE is_active = TRUE")
        .fetch_all(&db_pool)
        .await?;

    if db_symbols.is_empty() {
        error!("No active symbols found in DB. Please seed the database first.");
        return Ok(());
    }

    info!("Loaded {} active symbols from DB.", db_symbols.len());

    // 4. Set up starting prices for tracking
    let mut initial_price_tracker = HashMap::new();
    for sym in &db_symbols {
        let base_price = match sym.name.as_str() {
            "EURUSDT" => Decimal::from_str("1.08500").unwrap(),
            "GBPUSDT" => Decimal::from_str("1.27200").unwrap(),
            "PAXGUSDT" => Decimal::from_str("4174.66").unwrap(), // Set to actual Gold price from 2026
            "BTCUSDT" => Decimal::from_str("62180.00").unwrap(),  // Set to actual BTC price
            "USDTJPY" => Decimal::from_str("158.450").unwrap(),
            "AUDUSDT" => Decimal::from_str("0.66510").unwrap(),
            "USDCAD" => Decimal::from_str("1.36820").unwrap(),
            "EURGBP" => Decimal::from_str("0.84430").unwrap(),
            "EURJPY" => Decimal::from_str("170.210").unwrap(),
            "GBPJPY" => Decimal::from_str("201.550").unwrap(),
            _ => Decimal::from_str("100.000").unwrap(),
        };
        initial_price_tracker.insert(sym.name.clone(), (base_price, sym.clone()));
    }

    // Wrap price tracker in thread-safe Arc-RwLock to share between WebSocket listener and Simulator loop
    let price_tracker = Arc::new(RwLock::new(initial_price_tracker));

    // 5. Spawn Twelve Data WebSocket Listener Task for real live feeds (Forex, Gold, Crypto)
    let mut redis_conn_td = redis_client.get_multiplexed_tokio_connection().await?;
    let key_clone = twelvedata_api_key.clone();
    let price_tracker_clone = Arc::clone(&price_tracker);
    
    tokio::spawn(async move {
        let td_url = format!("wss://ws.twelvedata.com/v1/quotes/price?apikey={}", key_clone);
        info!("Connecting to Twelve Data WebSocket API...");

        loop {
            match tokio_tungstenite::connect_async(&td_url).await {
                Ok((ws_stream, _)) => {
                    info!("Connected to Twelve Data WebSocket API successfully.");
                    let (mut write_stream, mut read_stream) = ws_stream.split();

                    // Send subscription action for EUR/USD, GBP/USD, XAU/USD (Gold) and BTC/USD
                    // Twelve Data Free Trial will accept first 3 symbols and fail the rest warning-wise, which is fine
                    let sub_msg = serde_json::json!({
                        "action": "subscribe",
                        "params": {
                            "symbols": "EUR/USD,GBP/USD,XAU/USD,BTC/USD,USD/JPY,AUD/USD,USD/CAD,EUR/GBP,EUR/JPY,GBP/JPY"
                        }
                    });

                    if let Err(e) = write_stream.send(tokio_tungstenite::tungstenite::Message::Text(sub_msg.to_string())).await {
                        error!("Failed to send subscribe action to Twelve Data: {}", e);
                    } else {
                        info!("Sent subscription request to Twelve Data feeds.");
                    }

                    while let Some(message_result) = read_stream.next().await {
                        match message_result {
                            Ok(msg) => {
                                if let tokio_tungstenite::tungstenite::Message::Text(text) = msg {
                                    if let Ok(td_json) = serde_json::from_str::<serde_json::Value>(&text) {
                                        let event = td_json["event"].as_str().unwrap_or("");
                                        if event == "price" {
                                            if let Some(symbol_raw) = td_json["symbol"].as_str() {
                                                // Map Twelve Data symbol format to our Broker symbol format
                                                let broker_symbol = match symbol_raw {
                                                    "EUR/USD" => "EURUSDT",
                                                    "GBP/USD" => "GBPUSDT",
                                                    "XAU/USD" => "PAXGUSDT",
                                                    "BTC/USD" => "BTCUSDT",
                                                    "USD/JPY" => "USDTJPY",
                                                    "AUD/USD" => "AUDUSDT",
                                                    "USD/CAD" => "USDCAD",
                                                    "EUR/GBP" => "EURGBP",
                                                    "EUR/JPY" => "EURJPY",
                                                    "GBP/JPY" => "GBPJPY",
                                                    other => other,
                                                };

                                                // Extract price
                                                let parse_f64 = |val: &serde_json::Value| -> Option<f64> {
                                                    val.as_f64().or_else(|| val.as_str().and_then(|s| s.parse::<f64>().ok()))
                                                };

                                                if let Some(price_val) = parse_f64(&td_json["price"]) {
                                                    if let Some(price_dec) = Decimal::from_f64_retain(price_val) {
                                                        // Update the shared price tracker base price so simulation continues from this price!
                                                        {
                                                            let mut tracker = price_tracker_clone.write().await;
                                                            if let Some(entry) = tracker.get_mut(broker_symbol) {
                                                                entry.0 = price_dec;
                                                            }
                                                        }

                                                        // Calculate Bid/Ask based on spread markup
                                                        let spread = match broker_symbol {
                                                            "EURUSDT" => Decimal::from_str("0.00015").unwrap(),
                                                            "GBPUSDT" => Decimal::from_str("0.00020").unwrap(),
                                                            "PAXGUSDT" => Decimal::from_str("0.35").unwrap(),
                                                            "BTCUSDT" => Decimal::from_str("15.00").unwrap(),
                                                            "USDTJPY" => Decimal::from_str("0.015").unwrap(),
                                                            "AUDUSDT" => Decimal::from_str("0.00015").unwrap(),
                                                            "USDCAD" => Decimal::from_str("0.00018").unwrap(),
                                                            "EURGBP" => Decimal::from_str("0.00012").unwrap(),
                                                            "EURJPY" => Decimal::from_str("0.018").unwrap(),
                                                            "GBPJPY" => Decimal::from_str("0.022").unwrap(),
                                                            _ => price_dec * Decimal::from_str("0.0002").unwrap(),
                                                        };

                                                        let half_spread = spread / Decimal::from(2);
                                                        let bid_val = price_val - half_spread.to_f64().unwrap_or(0.0);
                                                        let ask_val = price_val + half_spread.to_f64().unwrap_or(0.0);

                                                        if let (Some(bid), Some(ask)) = (Decimal::from_f64_retain(bid_val), Decimal::from_f64_retain(ask_val)) {
                                                            let tick = Tick {
                                                                symbol: broker_symbol.to_string(),
                                                                bid,
                                                                ask,
                                                                timestamp: td_json["timestamp"].as_i64().map(|t| t * 1000).unwrap_or_else(|| chrono::Utc::now().timestamp_millis()),
                                                            };

                                                            if let Ok(tick_json) = serde_json::to_string(&tick) {
                                                                // Broadcast tick to subscribers
                                                                let _: Result<(), _> = redis_conn_td.publish("ticks", &tick_json).await;
                                                                // Cache latest tick in Redis key
                                                                let cache_key = format!("tick:{}", broker_symbol);
                                                                let _: Result<(), _> = redis_conn_td.set(&cache_key, &tick_json).await;
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Err(e) => {
                                error!("Twelve Data WebSocket stream error: {}. Attempting to reconnect...", e);
                                break;
                            }
                        }
                    }
                }
                Err(e) => {
                    error!("Failed to connect to Twelve Data WebSocket API: {}. Retrying in 5 seconds...", e);
                }
            }
            sleep(Duration::from_secs(5)).await;
        }
    });

    let mut rng = rand::thread_rng();

    // 6. Simulation & Price Distribution loop (Hybrid Engine)
    info!("Running hybrid price distribution loop...");
    loop {
        let loop_start = Instant::now();

        // Scope the write lock so we release it before sleeping
        {
            let mut tracker = price_tracker.write().await;
            
            for (symbol_name, (current_base, sym_info)) in tracker.iter_mut() {
                // Random walk price change factor
                let delta = match symbol_name.as_str() {
                    "EURGBP" => {
                        let pips = rng.gen_range(-5..=5) as f64;
                        Decimal::from_f64_retain(pips * 0.00001).unwrap()
                    }
                    _ => {
                        let pct = rng.gen_range(-10..=10) as f64;
                        Decimal::from_f64_retain(pct * 0.0003).unwrap() // Small natural fluctuations
                    }
                };

                // Calculate new base price
                let new_base = (*current_base + delta).max(Decimal::from(1) / Decimal::from(1000));
                *current_base = new_base;

                // Calculate Bid and Ask based on spread markup
                let half_spread = sym_info.spread_markup / Decimal::from(2);
                let bid = (new_base - half_spread).round_dp(sym_info.digits as u32);
                let ask = (new_base + half_spread).round_dp(sym_info.digits as u32);

                let tick = Tick {
                    symbol: symbol_name.clone(),
                    bid,
                    ask,
                    timestamp: chrono::Utc::now().timestamp_millis(),
                };

                // Serialize and distribute
                if let Ok(tick_json) = serde_json::to_string(&tick) {
                    let _: Result<(), redis::RedisError> = redis_conn.publish("ticks", &tick_json).await;
                    let cache_key = format!("tick:{}", symbol_name);
                    let _: Result<(), redis::RedisError> = redis_conn.set(&cache_key, &tick_json).await;
                }
            }
        }

        // Sleep for ~400ms to maintain smooth, continuous feed
        let elapsed = loop_start.elapsed();
        let sleep_dur = Duration::from_millis(400).saturating_sub(elapsed);
        sleep(sleep_dur).await;
    }
}
