use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        State,
    },
    http::{header, HeaderMap, StatusCode},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use axum_extra::headers::{authorization::Bearer, Authorization};
use bcrypt::{hash, verify, DEFAULT_COST};
use common::db::init_db;
use common::models::{Order, Position, Symbol, Tick, TradeRequest, TradingAccount, User, WsAction};
use common::redis_client::init_redis;
use futures::{sink::SinkExt, stream::StreamExt};
use jsonwebtoken::{decode, encode, DecodingKey, EncodingKey, Header, Validation};
use redis::AsyncCommands;
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use sqlx::PgPool;
use std::collections::HashSet;
use std::env;
use std::net::SocketAddr;
use std::sync::{Arc, RwLock};
use tower_http::cors::{Any, CorsLayer};
use tracing::{error, info};
use tracing_subscriber::{fmt, prelude::*, EnvFilter};
use uuid::Uuid;

#[derive(Clone)]
struct AppState {
    db: PgPool,
    redis: redis::Client,
    jwt_secret: String,
}

#[derive(Debug, Serialize, Deserialize)]
struct Claims {
    sub: String, // User ID
    exp: usize,
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    // 1. Initialize logging
    tracing_subscriber::registry()
        .with(fmt::layer())
        .with(EnvFilter::from_default_env())
        .init();

    info!("Starting Gateway API Service...");

    dotenvy::dotenv().ok();
    let jwt_secret = env::var("JWT_SECRET").unwrap_or_else(|_| "secret".to_string());

    // 2. Connect DB and Redis
    let db_pool = init_db().await?;
    let redis_client = init_redis()?;

    let state = AppState {
        db: db_pool,
        redis: redis_client,
        jwt_secret,
    };

    // 3. CORS Layer
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    // 4. Router setup
    let app = Router::new()
        .route("/auth/register", post(register))
        .route("/auth/login", post(login))
        .route("/accounts", get(get_accounts))
        .route("/positions", get(get_positions))
        .route("/trade", post(place_trade))
        .route("/ws", get(ws_handler))
        .route("/symbols/search", get(search_symbols))
        .route("/candles", get(get_candles))
        .route("/prices", get(get_live_prices))
        .layer(cors)
        .with_state(state);

    let addr = SocketAddr::from(([0, 0, 0, 0], 8080));
    let listener = tokio::net::TcpListener::bind(&addr).await?;
    info!("Gateway API listening on http://{}", addr);
    axum::serve(listener, app).await?;

    Ok(())
}

// REST JWT helper extractor
async fn get_user_id_from_headers(headers: &HeaderMap, secret: &str) -> Result<Uuid, (StatusCode, Json<serde_json::Value>)> {
    let auth_header = headers
        .get(header::AUTHORIZATION)
        .and_then(|h| h.to_str().ok())
        .ok_or((StatusCode::UNAUTHORIZED, Json(serde_json::json!({"error": "Missing authorization token"}))))?;

    if !auth_header.starts_with("Bearer ") {
        return Err((StatusCode::UNAUTHORIZED, Json(serde_json::json!({"error": "Invalid token format"}))));
    }

    let token = &auth_header[7..];
    let token_data = decode::<Claims>(
        token,
        &DecodingKey::from_secret(secret.as_bytes()),
        &Validation::default(),
    )
    .map_err(|_| (StatusCode::UNAUTHORIZED, Json(serde_json::json!({"error": "Invalid or expired token"}))))?;

    let user_id = Uuid::parse_str(&token_data.claims.sub)
        .map_err(|_| (StatusCode::UNAUTHORIZED, Json(serde_json::json!({"error": "Invalid token subject"}))))?;

    Ok(user_id)
}

// ----------------- Auth API -----------------

#[derive(Deserialize)]
struct RegisterReq {
    email: String,
    password: String,
    full_name: Option<String>,
    country: Option<String>,
}

async fn register(
    State(state): State<AppState>,
    Json(payload): Json<RegisterReq>,
) -> impl IntoResponse {
    let hashed = match hash(&payload.password, DEFAULT_COST) {
        Ok(h) => h,
        Err(_) => return (StatusCode::INTERNAL_SERVER_ERROR, Json(serde_json::json!({"error": "Failed to hash password"}))),
    };

    let user_id = Uuid::new_v4();
    
    // Insert user into PostgreSQL
    let query_res = sqlx::query(
        "INSERT INTO users (id, email, password_hash, full_name, country, kyc_status) 
         VALUES ($1, $2, $3, $4, $5, 'APPROVED')"
    )
    .bind(user_id)
    .bind(&payload.email)
    .bind(&hashed)
    .bind(&payload.full_name)
    .bind(&payload.country)
    .execute(&state.db)
    .await;

    match query_res {
        Ok(_) => {
            // Automatically open a default standard account with $10,000 balance
            let account_id = 100000 + rand::random::<i32>().abs() % 900000;
            let _ = sqlx::query(
                "INSERT INTO trading_accounts (id, user_id, balance, credit, leverage, account_type, status) 
                 VALUES ($1, $2, 10000.00, 0.00, 100, 'STANDARD', 'ACTIVE')"
            )
            .bind(account_id)
            .bind(user_id)
            .execute(&state.db)
            .await;

            let _ = sqlx::query(
                "INSERT INTO transactions (account_id, transaction_type, amount, comment) 
                 VALUES ($1, 'DEPOSIT', 10000.00, 'Demo registration deposit')"
            )
            .bind(account_id)
            .execute(&state.db)
            .await;

            (
                StatusCode::CREATED,
                Json(serde_json::json!({
                    "message": "User registered successfully",
                    "user_id": user_id,
                    "demo_account_id": account_id
                })),
            )
        }
        Err(e) => {
            error!("Registration failed: {:?}", e);
            (StatusCode::BAD_REQUEST, Json(serde_json::json!({"error": "Email already exists"})))
        }
    }
}

#[derive(Deserialize)]
struct LoginReq {
    email: String,
    password: String,
}

async fn login(
    State(state): State<AppState>,
    Json(payload): Json<LoginReq>,
) -> impl IntoResponse {
    let user = sqlx::query_as::<_, User>("SELECT * FROM users WHERE email = $1")
        .bind(&payload.email)
        .fetch_optional(&state.db)
        .await;

    let user = match user {
        Ok(Some(u)) => u,
        _ => return (StatusCode::UNAUTHORIZED, Json(serde_json::json!({"error": "Invalid email or password"}))),
    };

    if !verify(&payload.password, &user.password_hash).unwrap_or(false) {
        return (StatusCode::UNAUTHORIZED, Json(serde_json::json!({"error": "Invalid email or password"})));
    }

    // Generate JWT
    let exp = chrono::Utc::now()
        .checked_add_signed(chrono::Duration::days(1))
        .unwrap()
        .timestamp() as usize;

    let claims = Claims {
        sub: user.id.to_string(),
        exp,
    };

    let token = encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(state.jwt_secret.as_bytes()),
    )
    .unwrap();

    (
        StatusCode::OK,
        Json(serde_json::json!({
            "token": token,
            "user": {
                "id": user.id,
                "email": user.email,
                "full_name": user.full_name
            }
        })),
    )
}

// ----------------- Trading API -----------------

async fn get_accounts(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> impl IntoResponse {
    let user_id = match get_user_id_from_headers(&headers, &state.jwt_secret).await {
        Ok(id) => id,
        Err(e) => return e,
    };

    let accounts = sqlx::query_as::<_, TradingAccount>(
        "SELECT * FROM trading_accounts WHERE user_id = $1"
    )
    .bind(user_id)
    .fetch_all(&state.db)
    .await;

    match accounts {
        Ok(list) => {
            let res: Vec<_> = list.into_iter().map(|a| {
                serde_json::json!({
                    "id": a.id,
                    "balance": a.balance,
                    "credit": a.credit,
                    "leverage": a.leverage,
                    "account_type": a.account_type,
                    "status": a.status
                })
            }).collect();
            (StatusCode::OK, Json(serde_json::json!(res)))
        }
        Err(_) => (StatusCode::INTERNAL_SERVER_ERROR, Json(serde_json::json!({"error": "Database error"}))),
    }
}

async fn get_positions(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> impl IntoResponse {
    let user_id = match get_user_id_from_headers(&headers, &state.jwt_secret).await {
        Ok(id) => id,
        Err(e) => return e,
    };

    // Fetch positions for all trading accounts owned by this user
    let positions = sqlx::query_as::<_, Position>(
        "SELECT p.* FROM positions p 
         JOIN trading_accounts a ON p.account_id = a.id 
         WHERE a.user_id = $1",
    )
    .bind(user_id)
    .fetch_all(&state.db)
    .await;

    match positions {
        Ok(pos_list) => (StatusCode::OK, Json(serde_json::json!(pos_list))),
        Err(e) => {
            error!("Failed to fetch positions: {:?}", e);
            (StatusCode::INTERNAL_SERVER_ERROR, Json(serde_json::json!({"error": "Database error"})))
        }
    }
}

async fn place_trade(
    State(state): State<AppState>,
    headers: HeaderMap,
    Json(payload): Json<TradeRequest>,
) -> impl IntoResponse {
    let user_id = match get_user_id_from_headers(&headers, &state.jwt_secret).await {
        Ok(id) => id,
        Err(e) => return e,
    };

    // 1. Verify user owns the trading account and the account is active
    let account = sqlx::query_as::<_, TradingAccount>(
        "SELECT * FROM trading_accounts WHERE id = $1 AND user_id = $2"
    )
    .bind(payload.account_id)
    .bind(user_id)
    .fetch_optional(&state.db)
    .await;

    let account = match account {
        Ok(Some(a)) => a,
        _ => return (StatusCode::FORBIDDEN, Json(serde_json::json!({"error": "Unauthorized or invalid trading account"}))),
    };

    if account.status != "ACTIVE" {
        return (StatusCode::BAD_REQUEST, Json(serde_json::json!({"error": "Trading account is suspended or read-only"})));
    }

    // 2. Insert order into DB as PENDING
    let insert_res = sqlx::query_scalar::<_, i64>(
        "INSERT INTO orders (account_id, symbol, order_type, execution_type, volume, requested_price, stop_loss, take_profit, status) 
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'PENDING') RETURNING id"
    )
    .bind(payload.account_id)
    .bind(&payload.symbol)
    .bind(&payload.order_type)
    .bind(&payload.execution_type)
    .bind(payload.volume)
    .bind(payload.requested_price)
    .bind(payload.stop_loss)
    .bind(payload.take_profit)
    .fetch_one(&state.db)
    .await;

    let order_id = match insert_res {
        Ok(id) => id,
        Err(e) => {
            error!("Failed to insert order: {:?}", e);
            return (StatusCode::BAD_REQUEST, Json(serde_json::json!({"error": "Failed to place order. Invalid symbol?"})));
        }
    };

    // 3. Push Order ID to Redis queue "trade_queue" so matching engine processes it
    let mut redis_conn = match state.redis.get_multiplexed_tokio_connection().await {
        Ok(c) => c,
        Err(_) => return (StatusCode::INTERNAL_SERVER_ERROR, Json(serde_json::json!({"error": "Failed to connect to Redis"}))),
    };

    let _: Result<(), redis::RedisError> = redis_conn.rpush("trade_queue", order_id.to_string()).await;

    (
        StatusCode::ACCEPTED,
        Json(serde_json::json!({
            "status": "PENDING",
            "order_id": order_id,
            "message": "Order placed in matching queue"
        })),
    )
}

// ----------------- WebSocket Real-time API -----------------

async fn ws_handler(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
) -> impl IntoResponse {
    ws.on_upgrade(|socket| handle_websocket(socket, state))
}

async fn handle_websocket(socket: WebSocket, state: AppState) {
    let (mut ws_sender, mut ws_receiver) = socket.split();

    // Channel to coordinate thread-safe WebSocket writing
    let (tx_ws, mut rx_ws) = tokio::sync::mpsc::channel::<Message>(100);

    // Keep track of symbols subscribed by this specific client
    let subscribed_symbols = Arc::new(RwLock::new(HashSet::<String>::new()));

    // Task 1: Write messages back to WebSocket client
    let write_task = tokio::spawn(async move {
        while let Some(msg) = rx_ws.recv().await {
            if ws_sender.send(msg).await.is_err() {
                break;
            }
        }
    });

    // Task 2: Subscribe to Redis "ticks" and "trade_updates" channels, forward to client
    let redis_sub_client = state.redis.clone();
    let sub_symbols = Arc::clone(&subscribed_symbols);
    let tx_ws_pub = tx_ws.clone();

    let pubsub_task = tokio::spawn(async move {
        if let Ok(pubsub_conn) = redis_sub_client.get_async_pubsub().await {
            let mut pubsub_conn = pubsub_conn;
            let _ = pubsub_conn.subscribe("ticks").await;
            let _ = pubsub_conn.subscribe("trade_updates").await;

            let mut message_stream = pubsub_conn.on_message();

            while let Some(msg) = message_stream.next().await {
                let channel = msg.get_channel_name();
                let payload: String = match msg.get_payload() {
                    Ok(p) => p,
                    Err(_) => continue,
                };

                if channel == "ticks" {
                    // Check subscription status
                    if let Ok(tick) = serde_json::from_str::<Tick>(&payload) {
                        let is_subscribed = {
                            let lock = sub_symbols.read().unwrap();
                            lock.contains(&tick.symbol)
                        };

                        if is_subscribed {
                            let _ = tx_ws_pub.send(Message::Text(payload)).await;
                        }
                    }
                } else if channel == "trade_updates" {
                    // Send trade execution alerts directly
                    let _ = tx_ws_pub.send(Message::Text(payload)).await;
                }
            }
        }
    });

    // Task 3: Receive subscription commands from the Client
    while let Some(Ok(msg)) = ws_receiver.next().await {
        if let Message::Text(text) = msg {
            if let Ok(action) = serde_json::from_str::<WsAction>(&text) {
                match action {
                    WsAction::Subscribe { symbols } => {
                        let mut lock = subscribed_symbols.write().unwrap();
                        for sym in symbols {
                            info!("WebSocket client subscribed to {}", sym);
                            lock.insert(sym);
                        }
                    }
                    WsAction::Unsubscribe { symbols } => {
                        let mut lock = subscribed_symbols.write().unwrap();
                        for sym in symbols {
                            info!("WebSocket client unsubscribed from {}", sym);
                            lock.remove(&sym);
                        }
                    }
                }
            }
        }
    }

    // Cleanup when WebSocket client disconnects
    pubsub_task.abort();
    write_task.abort();
}

async fn search_symbols(
    State(_state): State<AppState>,
    axum::extract::Query(params): axum::extract::Query<std::collections::HashMap<String, String>>,
) -> impl IntoResponse {
    let query = params.get("q").cloned().unwrap_or_default();
    if query.is_empty() {
        return (StatusCode::OK, Json(serde_json::json!({ "data": [] }))).into_response();
    }
    
    let apikey = std::env::var("TWELVEDATA_API_KEY").unwrap_or_default();
    let url = format!("https://api.twelvedata.com/symbol_search?symbol={}&apikey={}", query, apikey);
    
    match reqwest::get(&url).await {
        Ok(resp) => {
            if let Ok(json) = resp.json::<serde_json::Value>().await {
                (StatusCode::OK, Json(json)).into_response()
            } else {
                (StatusCode::BAD_GATEWAY, Json(serde_json::json!({ "error": "Invalid response from Twelve Data" }))).into_response()
            }
        }
        Err(e) => {
            error!("Twelve Data search error: {:?}", e);
            (StatusCode::INTERNAL_SERVER_ERROR, Json(serde_json::json!({ "error": "Failed to connect to Twelve Data" }))).into_response()
        }
    }
}

/// Map internal broker symbol to Twelve Data format (e.g. EURUSDT → EUR/USD).
fn broker_to_td_symbol(broker: &str) -> String {
    match broker {
        "EURUSDT" => "EUR/USD".to_string(),
        "GBPUSDT" => "GBP/USD".to_string(),
        "PAXGUSDT" => "XAU/USD".to_string(),
        "BTCUSDT" => "BTC/USD".to_string(),
        "USDTJPY" => "USD/JPY".to_string(),
        "AUDUSDT" => "AUD/USD".to_string(),
        "USDCAD" => "USD/CAD".to_string(),
        "EURGBP" => "EUR/GBP".to_string(),
        "EURJPY" => "EUR/JPY".to_string(),
        "GBPJPY" => "GBP/JPY".to_string(),
        other if other.contains('/') => other.to_string(),
        other => {
            // Heuristic: ETHUSD → ETH/USD, BTCUSDT → BTC/USD
            const QUOTES: &[&str] = &["USDT", "USD", "JPY", "EUR", "GBP", "CAD", "AUD", "CHF", "NZD"];
            for q in QUOTES {
                if other.len() > q.len() && other.ends_with(q) {
                    let base = &other[..other.len() - q.len()];
                    let quote = if *q == "USDT" { "USD" } else { q };
                    return format!("{}/{}", base, quote);
                }
            }
            other.to_string()
        }
    }
}

fn spread_for_symbol(broker_sym: &str) -> f64 {
    if broker_sym.starts_with("BTC") {
        15.0
    } else if broker_sym.starts_with("PAXG") {
        0.35
    } else if broker_sym.contains("JPY") {
        0.022
    } else {
        0.00015
    }
}

fn json_to_f64(v: &serde_json::Value) -> Option<f64> {
    if let Some(s) = v.as_str() {
        s.parse().ok()
    } else {
        v.as_f64()
    }
}

fn is_td_error(json: &serde_json::Value) -> bool {
    json.get("status").and_then(|s| s.as_str()) == Some("error")
}

fn parse_quote_entry(entry: &serde_json::Value, broker_sym: &str) -> Option<serde_json::Value> {
    if entry.is_null() || !entry.is_object() || is_td_error(entry) {
        return None;
    }
    let price = json_to_f64(&entry["close"])
        .or_else(|| json_to_f64(&entry["price"]))
        .filter(|p| *p > 0.0)?;
    let name = entry["name"].as_str().unwrap_or("").to_string();
    let spread = spread_for_symbol(broker_sym);
    Some(serde_json::json!({
        "price": price,
        "bid": price,
        "ask": price + spread,
        "name": name,
        "td_symbol": broker_to_td_symbol(broker_sym),
    }))
}

fn td_api_url(path: &str, params: &[(&str, &str)]) -> Option<reqwest::Url> {
    let base = format!("https://api.twelvedata.com{}", path);
    reqwest::Url::parse_with_params(&base, params).ok()
}

/// Resolve Twelve Data symbol: prefer explicit `td` query, else map from broker symbol.
fn resolve_td_symbol(broker: &str, td_override: Option<&str>) -> String {
    if let Some(td) = td_override {
        let t = td.trim();
        if !t.is_empty() {
            return t.to_string();
        }
    }
    broker_to_td_symbol(broker)
}

// Fetch historical OHLC candlestick data from Twelve Data Time Series API
// GET /candles?symbol=EURUSDT&td=EUR/USD&interval=5min&outputsize=100
async fn get_candles(
    State(_state): State<AppState>,
    axum::extract::Query(params): axum::extract::Query<std::collections::HashMap<String, String>>,
) -> impl IntoResponse {
    let symbol = params.get("symbol").cloned().unwrap_or_else(|| "EURUSDT".to_string());
    let interval = params.get("interval").cloned().unwrap_or_else(|| "5min".to_string());
    let outputsize = params.get("outputsize").cloned().unwrap_or_else(|| "100".to_string());
    let td_symbol = resolve_td_symbol(&symbol, params.get("td").map(|s| s.as_str()));

    let apikey = std::env::var("TWELVEDATA_API_KEY").unwrap_or_default();
    let Some(url) = td_api_url(
        "/time_series",
        &[
            ("symbol", td_symbol.as_str()),
            ("interval", interval.as_str()),
            ("outputsize", outputsize.as_str()),
            ("apikey", apikey.as_str()),
        ],
    ) else {
        return (
            StatusCode::BAD_REQUEST,
            Json(serde_json::json!({ "error": "Invalid symbol" })),
        )
            .into_response();
    };

    match reqwest::get(url).await {
        Ok(resp) => {
            match resp.json::<serde_json::Value>().await {
                Ok(json) => {
                    if is_td_error(&json) {
                        return (
                            StatusCode::BAD_GATEWAY,
                            Json(serde_json::json!({
                                "error": json["message"].as_str().unwrap_or("Twelve Data error"),
                                "td_symbol": td_symbol,
                            })),
                        )
                            .into_response();
                    }
                    (StatusCode::OK, Json(json)).into_response()
                }
                Err(_) => (
                    StatusCode::BAD_GATEWAY,
                    Json(serde_json::json!({ "error": "Invalid response from Twelve Data" })),
                )
                    .into_response(),
            }
        }
        Err(e) => {
            error!("Twelve Data time_series error: {:?}", e);
            (
                StatusCode::INTERNAL_SERVER_ERROR,
                Json(serde_json::json!({ "error": "Failed to connect to Twelve Data" })),
            )
                .into_response()
        }
    }
}

async fn fetch_td_json(path: &str, symbol: &str, apikey: &str) -> Option<serde_json::Value> {
    let url = td_api_url(path, &[("symbol", symbol), ("apikey", apikey)])?;
    let resp = reqwest::get(url).await.ok()?;
    let json = resp.json::<serde_json::Value>().await.ok()?;
    if is_td_error(&json) {
        return None;
    }
    Some(json)
}

/// Fetch one symbol: try /quote (price+name), fall back to /price.
async fn fetch_one_price(broker_sym: &str, td_sym: &str, apikey: &str) -> Option<serde_json::Value> {
    if let Some(json) = fetch_td_json("/quote", td_sym, apikey).await {
        // Single-symbol quote is a flat object
        if let Some(quote) = parse_quote_entry(&json, broker_sym) {
            let mut q = quote;
            if let Some(obj) = q.as_object_mut() {
                obj.insert("td_symbol".to_string(), serde_json::json!(td_sym));
            }
            return Some(q);
        }
        // Multi-key response keyed by TD symbol
        if let Some(quote) = parse_quote_entry(&json[td_sym], broker_sym) {
            let mut q = quote;
            if let Some(obj) = q.as_object_mut() {
                obj.insert("td_symbol".to_string(), serde_json::json!(td_sym));
            }
            return Some(q);
        }
    }

    // Fallback: lightweight /price endpoint
    if let Some(json) = fetch_td_json("/price", td_sym, apikey).await {
        let price = json_to_f64(&json["price"]).filter(|p| *p > 0.0)?;
        let spread = spread_for_symbol(broker_sym);
        return Some(serde_json::json!({
            "price": price,
            "bid": price,
            "ask": price + spread,
            "name": "",
            "td_symbol": td_sym,
        }));
    }

    None
}

// GET /prices — fetch live quotes (price + instrument name) from Twelve Data
// Optional: ?symbol=EURUSDT&td=EUR/USD to fetch a single symbol (used when adding to watchlist)
// Returns: { "EURUSDT": { "price": 1.08512, "bid": ..., "ask": ..., "name": "...", "td_symbol": "EUR/USD" }, ... }
async fn get_live_prices(
    State(_state): State<AppState>,
    axum::extract::Query(params): axum::extract::Query<std::collections::HashMap<String, String>>,
) -> impl IntoResponse {
    let apikey = std::env::var("TWELVEDATA_API_KEY").unwrap_or_default();

    let default_symbols: &[&str] = &[
        "EURUSDT", "GBPUSDT", "PAXGUSDT", "BTCUSDT", "USDTJPY", "AUDUSDT", "USDCAD", "EURGBP",
        "EURJPY", "GBPJPY",
    ];

    let td_override = params.get("td").cloned();

    let requested: Vec<String> = if let Some(sym) = params.get("symbol") {
        let s = sym.trim();
        if s.is_empty() {
            return (
                StatusCode::BAD_REQUEST,
                Json(serde_json::json!({ "error": "symbol is empty" })),
            )
                .into_response();
        }
        vec![s.to_string()]
    } else {
        default_symbols.iter().map(|s| s.to_string()).collect()
    };

    let pairs: Vec<(String, String)> = requested
        .iter()
        .map(|broker| {
            (
                broker.clone(),
                resolve_td_symbol(broker, td_override.as_deref()),
            )
        })
        .collect();

    // Single-symbol path: dedicated fetch with quote→price fallback
    if pairs.len() == 1 {
        let (broker_sym, td_sym) = &pairs[0];
        let mut result = serde_json::Map::new();
        if let Some(quote) = fetch_one_price(broker_sym, td_sym, &apikey).await {
            result.insert(broker_sym.clone(), quote);
        }
        return (StatusCode::OK, Json(serde_json::Value::Object(result))).into_response();
    }

    // Multi-symbol: batch /quote, then fill gaps via /price
    let symbols_param = pairs
        .iter()
        .map(|(_, td)| td.as_str())
        .collect::<Vec<_>>()
        .join(",");

    let mut result = serde_json::Map::new();

    if let Some(url) = td_api_url(
        "/quote",
        &[("symbol", symbols_param.as_str()), ("apikey", apikey.as_str())],
    ) {
        if let Ok(resp) = reqwest::get(url).await {
            if let Ok(json) = resp.json::<serde_json::Value>().await {
                if !is_td_error(&json) {
                    for (broker_sym, td_sym) in &pairs {
                        if let Some(mut quote) = parse_quote_entry(&json[td_sym], broker_sym) {
                            if let Some(obj) = quote.as_object_mut() {
                                obj.insert("td_symbol".to_string(), serde_json::json!(td_sym));
                            }
                            result.insert(broker_sym.clone(), quote);
                        }
                    }
                }
            }
        }
    }

    // Fill any missing symbols individually via /price
    for (broker_sym, td_sym) in &pairs {
        if result.contains_key(broker_sym) {
            continue;
        }
        if let Some(quote) = fetch_one_price(broker_sym, td_sym, &apikey).await {
            result.insert(broker_sym.clone(), quote);
        }
    }

    (StatusCode::OK, Json(serde_json::Value::Object(result))).into_response()
}
