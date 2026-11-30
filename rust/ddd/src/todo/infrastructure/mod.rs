//! Infrastructure layer of the `todo` bounded context: adapters for storage,
//! event publishing, and HTTP.

pub mod event_publisher;
pub mod http;
pub mod memory_repository;
pub mod redis_repository;
pub mod sqlite_repository;
