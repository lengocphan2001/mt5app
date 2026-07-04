use chrono::{DateTime, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use sqlx::FromRow;
use uuid::Uuid;

// 1. User Model
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct User {
    pub id: Uuid,
    pub email: String,
    pub password_hash: String,
    pub full_name: Option<String>,
    pub country: Option<String>,
    pub kyc_status: String, // PENDING, APPROVED, REJECTED
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

// 2. Trading Account Model
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct TradingAccount {
    pub id: i32,
    pub user_id: Uuid,
    pub balance: Decimal,
    pub credit: Decimal,
    pub leverage: i32,
    pub account_type: String, // STANDARD, ECN, CENT
    pub status: String,       // ACTIVE, READ_ONLY, SUSPENDED
    pub created_at: DateTime<Utc>,
}

// 3. Symbol Setting Model
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Symbol {
    pub name: String, // e.g. EURUSD, XAUUSD
    pub base_currency: String,
    pub quote_currency: String,
    pub contract_size: Decimal,
    pub min_volume: Decimal,
    pub max_volume: Decimal,
    pub step_volume: Decimal,
    pub spread_markup: Decimal,
    pub swap_long: Decimal,
    pub swap_short: Decimal,
    pub digits: i32,
    pub margin_percentage: Decimal,
    pub is_active: bool,
}

// 4. Order Model
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Order {
    pub id: i64,
    pub account_id: i32,
    pub symbol: String,
    pub order_type: String,     // BUY, SELL
    pub execution_type: String, // MARKET, LIMIT, STOP
    pub volume: Decimal,        // lots
    pub requested_price: Option<Decimal>,
    pub trigger_price: Option<Decimal>,
    pub stop_loss: Option<Decimal>,
    pub take_profit: Option<Decimal>,
    pub status: String,         // PENDING, FILLED, CANCELLED, REJECTED
    pub created_at: DateTime<Utc>,
    pub filled_at: Option<DateTime<Utc>>,
}

// 5. Position Model
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Position {
    pub id: i64,
    pub order_id: i64,
    pub account_id: i32,
    pub symbol: String,
    pub position_type: String, // BUY, SELL
    pub volume: Decimal,
    pub open_price: Decimal,
    pub sl: Option<Decimal>,
    pub tp: Option<Decimal>,
    pub swap: Decimal,
    pub commission: Decimal,
    pub open_time: DateTime<Utc>,
}

// 6. Transaction Model
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Transaction {
    pub id: Uuid,
    pub account_id: i32,
    pub transaction_type: String, // DEPOSIT, WITHDRAWAL, CREDIT, CORRECTION
    pub amount: Decimal,
    pub comment: Option<String>,
    pub created_at: DateTime<Utc>,
}

// Live Prices (Tick Data)
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Tick {
    pub symbol: String,
    pub bid: Decimal,
    pub ask: Decimal,
    pub timestamp: i64, // Epoch milliseconds
}

// REST Request payload to open/close trades
#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct TradeRequest {
    pub account_id: i32,
    pub symbol: String,
    pub order_type: String,     // BUY, SELL
    pub execution_type: String, // MARKET, LIMIT, STOP
    pub volume: Decimal,        // e.g. 0.1 lots
    pub requested_price: Option<Decimal>,
    pub stop_loss: Option<Decimal>,
    pub take_profit: Option<Decimal>,
}

// WebSocket client request payload
#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(tag = "action", content = "payload")]
pub enum WsAction {
    Subscribe { symbols: Vec<String> },
    Unsubscribe { symbols: Vec<String> },
}
