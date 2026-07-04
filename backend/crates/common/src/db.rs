use sqlx::postgres::PgPoolOptions;
use sqlx::PgPool;
use std::env;
use tracing::info;

pub async fn init_db() -> Result<PgPool, sqlx::Error> {
    dotenvy::dotenv().ok();
    let database_url = env::var("DATABASE_URL")
        .unwrap_or_else(|_| "postgres://postgres:password@localhost:5432/trading_db".to_string());

    info!("Connecting to PostgreSQL database...");

    let pool = PgPoolOptions::new()
        .max_connections(20)
        .connect(&database_url)
        .await?;

    info!("PostgreSQL database connection established successfully.");

    // Tự động tạo bảng & bơm dữ liệu
    setup_schema(&pool).await?;

    Ok(pool)
}

async fn setup_schema(pool: &PgPool) -> Result<(), sqlx::Error> {
    info!("Checking and running auto-schema initialization...");

    // Bật tiện ích pgcrypto để dùng gen_random_uuid() nếu cần
    sqlx::query("CREATE EXTENSION IF NOT EXISTS \"pgcrypto\";").execute(pool).await?;

    // 1. Users
    sqlx::query(r#"
        CREATE TABLE IF NOT EXISTS users (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            email VARCHAR(255) UNIQUE NOT NULL,
            password_hash VARCHAR(255) NOT NULL,
            full_name VARCHAR(100),
            country VARCHAR(100),
            kyc_status VARCHAR(20) DEFAULT 'PENDING',
            created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
        );
    "#).execute(pool).await?;

    // 2. Trading Accounts
    sqlx::query(r#"
        CREATE TABLE IF NOT EXISTS trading_accounts (
            id SERIAL PRIMARY KEY,
            user_id UUID REFERENCES users(id) ON DELETE CASCADE,
            balance NUMERIC(20, 8) DEFAULT 0.00,
            credit NUMERIC(20, 8) DEFAULT 0.00,
            leverage INT DEFAULT 100,
            account_type VARCHAR(20) NOT NULL,
            status VARCHAR(20) DEFAULT 'ACTIVE',
            created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
        );
    "#).execute(pool).await?;

    // 3. Symbols
    sqlx::query(r#"
        CREATE TABLE IF NOT EXISTS symbols (
            name VARCHAR(20) PRIMARY KEY,
            base_currency VARCHAR(10) NOT NULL,
            quote_currency VARCHAR(10) NOT NULL,
            contract_size NUMERIC(20, 8) NOT NULL,
            min_volume NUMERIC(10, 4) DEFAULT 0.01,
            max_volume NUMERIC(10, 4) DEFAULT 100.00,
            step_volume NUMERIC(10, 4) DEFAULT 0.01,
            spread_markup NUMERIC(10, 6) DEFAULT 0.000000,
            swap_long NUMERIC(10, 4) DEFAULT 0.00,
            swap_short NUMERIC(10, 4) DEFAULT 0.00,
            digits INT DEFAULT 5,
            margin_percentage NUMERIC(5, 2) DEFAULT 100.00,
            is_active BOOLEAN DEFAULT TRUE
        );
    "#).execute(pool).await?;

    // 4. Orders
    sqlx::query(r#"
        CREATE TABLE IF NOT EXISTS orders (
            id BIGSERIAL PRIMARY KEY,
            account_id INT REFERENCES trading_accounts(id) ON DELETE CASCADE,
            symbol VARCHAR(20) REFERENCES symbols(name),
            order_type VARCHAR(10) NOT NULL,
            execution_type VARCHAR(10) NOT NULL,
            volume NUMERIC(10, 4) NOT NULL,
            requested_price NUMERIC(20, 8),
            trigger_price NUMERIC(20, 8),
            stop_loss NUMERIC(20, 8),
            take_profit NUMERIC(20, 8),
            status VARCHAR(20) DEFAULT 'PENDING',
            created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
            filled_at TIMESTAMP WITH TIME ZONE
        );
    "#).execute(pool).await?;

    // 5. Positions
    sqlx::query(r#"
        CREATE TABLE IF NOT EXISTS positions (
            id BIGSERIAL PRIMARY KEY,
            order_id BIGINT REFERENCES orders(id),
            account_id INT REFERENCES trading_accounts(id) ON DELETE CASCADE,
            symbol VARCHAR(20) REFERENCES symbols(name),
            position_type VARCHAR(10) NOT NULL,
            volume NUMERIC(10, 4) NOT NULL,
            open_price NUMERIC(20, 8) NOT NULL,
            sl NUMERIC(20, 8),
            tp NUMERIC(20, 8),
            swap NUMERIC(20, 8) DEFAULT 0.00,
            commission NUMERIC(20, 8) DEFAULT 0.00,
            open_time TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
        );
    "#).execute(pool).await?;

    // 6. Transactions
    sqlx::query(r#"
        CREATE TABLE IF NOT EXISTS transactions (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            account_id INT REFERENCES trading_accounts(id) ON DELETE CASCADE,
            transaction_type VARCHAR(20) NOT NULL,
            amount NUMERIC(20, 8) NOT NULL,
            comment TEXT,
            created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
        );
    "#).execute(pool).await?;

    // Bơm dữ liệu nến nếu bảng trống
    let symbol_count: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM symbols").fetch_one(pool).await?;
    if symbol_count == 0 {
        info!("Seeding initial trading symbols...");
        sqlx::query(r#"
            INSERT INTO symbols (name, base_currency, quote_currency, contract_size, min_volume, max_volume, step_volume, spread_markup, swap_long, swap_short, digits, margin_percentage)
            VALUES 
            ('EURUSDT', 'EUR', 'USDT', 100000.00, 0.01, 100.00, 0.01, 0.00015, -5.5, -2.5, 5, 100.00),
            ('GBPUSDT', 'GBP', 'USDT', 100000.00, 0.01, 100.00, 0.01, 0.00020, -6.2, -1.8, 5, 100.00),
            ('PAXGUSDT', 'PAXG', 'USDT', 1.00, 0.01, 50.00, 0.01, 0.35, -15.0, 5.0, 2, 100.00),
            ('BTCUSDT', 'BTC', 'USDT', 1.00, 0.01, 10.00, 0.01, 15.00, -2.0, -2.0, 2, 100.00);
        "#).execute(pool).await?;
    }

    // Bơm user demo nếu chưa có
    let user_count: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM users").fetch_one(pool).await?;
    if user_count == 0 {
        info!("Seeding default demo user and trading account...");
        sqlx::query(
            "INSERT INTO users (id, email, password_hash, full_name, country, kyc_status) \
             VALUES ('a1b2c3d4-e5f6-7a8b-9c0d-1e2f3a4b5c6d', 'test@example.com', '$2b$12$4mU3Z.4zBw0lX46t23iEteZ2Gf5jR40e6.jM0p3e2K6h.yE7z1Q5q', 'Nguyen Van A', 'Vietnam', 'APPROVED')"
        ).execute(pool).await?;

        sqlx::query(
            "INSERT INTO trading_accounts (id, user_id, balance, credit, leverage, account_type, status) \
             VALUES (100001, 'a1b2c3d4-e5f6-7a8b-9c0d-1e2f3a4b5c6d', 10000.00, 0.00, 100, 'STANDARD', 'ACTIVE')"
        ).execute(pool).await?;

        sqlx::query(
            "INSERT INTO transactions (account_id, transaction_type, amount, comment) \
             VALUES (100001, 'DEPOSIT', 10000.00, 'Initial Deposit')"
        ).execute(pool).await?;
    }

    info!("Database auto-schema sync complete.");
    Ok(())
}
