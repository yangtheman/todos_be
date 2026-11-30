//! Frameworks & drivers: composition root. The only place that names every
//! concrete type and wires them together, including which store to use.

mod adapters;
mod entities;
mod use_cases;

use adapters::http::{UseCases, router};
use adapters::in_memory_repository::InMemoryTodoRepository;
use adapters::redis_repository::RedisTodoRepository;
use adapters::sqlite_repository::SqliteTodoRepository;
use std::sync::Arc;
use use_cases::{CreateTodo, DeleteTodo, GetTodo, ListTodos, TodoRepository, UpdateTodo};

const DEFAULT_PORT: u16 = 8201;
const DEFAULT_SQLITE_PATH: &str = "todos.db";
const DEFAULT_REDIS_URL: &str = "redis://localhost:6380";
const DEFAULT_REDIS_PREFIX: &str = "todos:rust:clean:";

fn env_or(name: &str, default: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| default.to_string())
}

/// Picks the repository from `STORAGE` (memory, sqlite, redis).
fn build_repository() -> Result<Arc<dyn TodoRepository>, String> {
    match env_or("STORAGE", "memory").as_str() {
        "memory" => Ok(Arc::new(InMemoryTodoRepository::default())),
        "sqlite" => {
            let path = env_or("SQLITE_PATH", DEFAULT_SQLITE_PATH);
            let repo = SqliteTodoRepository::open(&path)
                .map_err(|e| format!("cannot open SQLite database {path}: {e}"))?;
            tracing::info!(path, "storage: sqlite");
            Ok(Arc::new(repo))
        }
        "redis" => {
            let url = env_or("REDIS_URL", DEFAULT_REDIS_URL);
            let prefix = env_or("REDIS_PREFIX", DEFAULT_REDIS_PREFIX);
            let repo = RedisTodoRepository::connect(&url, &prefix)
                .map_err(|e| format!("cannot connect to Redis at {url}: {e}"))?;
            tracing::info!(url, prefix, "storage: redis");
            Ok(Arc::new(repo))
        }
        other => Err(format!(
            "unknown STORAGE value {other:?}; expected memory, sqlite, or redis"
        )),
    }
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt::init();

    let repo = build_repository().unwrap_or_else(|msg| {
        eprintln!("error: {msg}");
        std::process::exit(1);
    });
    let use_cases = Arc::new(UseCases {
        list: ListTodos::new(repo.clone()),
        get: GetTodo::new(repo.clone()),
        create: CreateTodo::new(repo.clone()),
        update: UpdateTodo::new(repo.clone()),
        delete: DeleteTodo::new(repo),
    });

    let port = std::env::var("PORT")
        .ok()
        .and_then(|p| p.parse().ok())
        .unwrap_or(DEFAULT_PORT);
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", port))
        .await
        .expect("bind port");
    tracing::info!(port, "todos (clean) listening on 127.0.0.1");
    axum::serve(listener, router(use_cases)).await.expect("server error");
}
