use std::env;
use tracing::info;

pub fn init_redis() -> Result<redis::Client, redis::RedisError> {
    dotenvy::dotenv().ok();
    let redis_url = env::var("REDIS_URL")
        .unwrap_or_else(|_| "redis://127.0.0.1:6379/0".to_string());

    info!("Connecting to Redis at {}...", redis_url);
    let client = redis::Client::open(redis_url)?;
    info!("Redis client initialized.");
    Ok(client)
}
