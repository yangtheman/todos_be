//! Interface adapters layer. Depends on `use_cases` and `entities`, never the reverse.

pub mod http;
pub mod in_memory_repository;
mod presenter;
pub mod redis_repository;
pub mod sqlite_repository;
