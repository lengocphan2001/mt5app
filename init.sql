-- 1. Bảng quản lý người dùng hệ thống
CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email VARCHAR(255) UNIQUE NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    full_name VARCHAR(100),
    country VARCHAR(100),
    kyc_status VARCHAR(20) DEFAULT 'PENDING', -- PENDING, APPROVED, REJECTED
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 2. Bảng quản lý tài khoản giao dịch
CREATE TABLE trading_accounts (
    id SERIAL PRIMARY KEY,
    user_id UUID REFERENCES users(id) ON DELETE CASCADE,
    balance NUMERIC(20, 8) DEFAULT 0.00,
    credit NUMERIC(20, 8) DEFAULT 0.00,
    leverage INT DEFAULT 100, -- Ví dụ: 100 có nghĩa là đòn bẩy 1:100
    account_type VARCHAR(20) NOT NULL, -- STANDARD, ECN, CENT
    status VARCHAR(20) DEFAULT 'ACTIVE', -- ACTIVE, READ_ONLY, SUSPENDED
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 3. Bảng cấu hình sản phẩm giao dịch (Symbols)
CREATE TABLE symbols (
    name VARCHAR(20) PRIMARY KEY, -- Ví dụ: EURUSD, XAUUSD, BTCUSD
    base_currency VARCHAR(10) NOT NULL,
    quote_currency VARCHAR(10) NOT NULL,
    contract_size NUMERIC(20, 8) NOT NULL, -- Ví dụ: Forex là 100,000, Vàng là 100
    min_volume NUMERIC(10, 4) DEFAULT 0.01, -- Lô tối thiểu
    max_volume NUMERIC(10, 4) DEFAULT 100.00, -- Lô tối đa
    step_volume NUMERIC(10, 4) DEFAULT 0.01,
    spread_markup NUMERIC(10, 6) DEFAULT 0.000000, -- Spread cộng thêm của sàn
    swap_long NUMERIC(10, 4) DEFAULT 0.00,
    swap_short NUMERIC(10, 4) DEFAULT 0.00,
    digits INT DEFAULT 5, -- Số chữ số thập phân sau dấu phẩy (Ví dụ EURUSD: 5, XAUUSD: 2)
    margin_percentage NUMERIC(5, 2) DEFAULT 100.00, -- Tỷ lệ ký quỹ yêu cầu
    is_active BOOLEAN DEFAULT TRUE
);

-- 4. Bảng quản lý lệnh (Orders)
CREATE TABLE orders (
    id BIGSERIAL PRIMARY KEY,
    account_id INT REFERENCES trading_accounts(id) ON DELETE CASCADE,
    symbol VARCHAR(20) REFERENCES symbols(name),
    order_type VARCHAR(10) NOT NULL, -- BUY, SELL
    execution_type VARCHAR(10) NOT NULL, -- MARKET, LIMIT, STOP
    volume NUMERIC(10, 4) NOT NULL, -- lots
    requested_price NUMERIC(20, 8), -- Giá đặt chờ
    trigger_price NUMERIC(20, 8), -- Giá khớp thực tế
    stop_loss NUMERIC(20, 8),
    take_profit NUMERIC(20, 8),
    status VARCHAR(20) DEFAULT 'PENDING', -- PENDING, FILLED, CANCELLED, REJECTED
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    filled_at TIMESTAMP WITH TIME ZONE
);

-- 5. Bảng quản lý vị thế đang mở (Positions)
CREATE TABLE positions (
    id BIGSERIAL PRIMARY KEY,
    order_id BIGINT REFERENCES orders(id),
    account_id INT REFERENCES trading_accounts(id) ON DELETE CASCADE,
    symbol VARCHAR(20) REFERENCES symbols(name),
    position_type VARCHAR(10) NOT NULL, -- BUY, SELL
    volume NUMERIC(10, 4) NOT NULL,
    open_price NUMERIC(20, 8) NOT NULL,
    sl NUMERIC(20, 8),
    tp NUMERIC(20, 8),
    swap NUMERIC(20, 8) DEFAULT 0.00,
    commission NUMERIC(20, 8) DEFAULT 0.00,
    open_time TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 6. Bảng giao dịch tiền tệ (Transactions)
CREATE TABLE transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id INT REFERENCES trading_accounts(id) ON DELETE CASCADE,
    transaction_type VARCHAR(20) NOT NULL, -- DEPOSIT, WITHDRAWAL, CREDIT, CORRECTION
    amount NUMERIC(20, 8) NOT NULL,
    comment TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 7. Bơm dữ liệu mẫu các sản phẩm giao dịch
INSERT INTO symbols (name, base_currency, quote_currency, contract_size, min_volume, max_volume, step_volume, spread_markup, swap_long, swap_short, digits, margin_percentage)
VALUES 
('EURUSD', 'EUR', 'USD', 100000.00, 0.01, 100.00, 0.01, 0.00015, -5.5, -2.5, 5, 100.00),
('GBPUSD', 'GBP', 'USD', 100000.00, 0.01, 100.00, 0.01, 0.00020, -6.2, -1.8, 5, 100.00),
('XAUUSD', 'XAU', 'USD', 100.00, 0.01, 50.00, 0.01, 0.35, -15.0, 5.0, 2, 100.00),
('BTCUSD', 'BTC', 'USD', 1.00, 0.01, 10.00, 0.01, 15.00, -2.0, -2.0, 2, 100.00);

-- 8. Tạo người dùng demo và tài khoản giao dịch mặc định
-- Mật khẩu hash tương đương với 'password123' dùng bcrypt
INSERT INTO users (id, email, password_hash, full_name, country, kyc_status)
VALUES ('a1b2c3d4-e5f6-7a8b-9c0d-1e2f3a4b5c6d', 'test@example.com', '$2b$12$4mU3Z.4zBw0lX46t23iEteZ2Gf5jR40e6.jM0p3e2K6h.yE7z1Q5q', 'Nguyen Van A', 'Vietnam', 'APPROVED');

INSERT INTO trading_accounts (id, user_id, balance, credit, leverage, account_type, status)
VALUES (100001, 'a1b2c3d4-e5f6-7a8b-9c0d-1e2f3a4b5c6d', 10000.00, 0.00, 100, 'STANDARD', 'ACTIVE');

INSERT INTO transactions (account_id, transaction_type, amount, comment)
VALUES (100001, 'DEPOSIT', 10000.00, 'Initial Deposit');
