//! Redis implementation of the domain's `TodoRepository` (`redis` crate).
//!
//! Key layout from API.md, under a configurable prefix:
//! - `<prefix>next_id`   counter; `INCR` allocates an id
//! - `<prefix>todo:<id>` the aggregate as JSON, same shape as the API resource
//! - `<prefix>ids`       sorted set, member and score = id, so `ZRANGE` is id order
//!
//! Loading rebuilds value objects through their constructors and the aggregate
//! through `Todo::reconstitute`, so no events are recorded.

use crate::todo::domain::{Description, RepositoryError, Title, Todo, TodoId, TodoRepository};
use chrono::{DateTime, SecondsFormat, Utc};
use redis::{Commands, Connection};
use serde::{Deserialize, Serialize};
use std::sync::Mutex;

pub struct RedisTodoRepository {
    // One synchronous connection, serialized by the Mutex. Fine for a demo;
    // a busy service would use a pool or the async ConnectionManager.
    conn: Mutex<Connection>,
    prefix: String,
}

/// Stored JSON. Kept here so serde stays out of the domain.
#[derive(Serialize, Deserialize)]
struct StoredTodo {
    id: u64,
    title: String,
    description: String,
    completed: bool,
    created_at: String,
    updated_at: String,
}

impl From<&Todo> for StoredTodo {
    fn from(t: &Todo) -> Self {
        Self {
            id: t.id().value(),
            title: t.title().as_str().to_string(),
            description: t.description().as_str().to_string(),
            completed: t.is_completed(),
            created_at: t.created_at().to_rfc3339_opts(SecondsFormat::Secs, true),
            updated_at: t.updated_at().to_rfc3339_opts(SecondsFormat::Secs, true),
        }
    }
}

impl StoredTodo {
    fn into_todo(self) -> Result<Todo, RepositoryError> {
        let corrupt = |e: String| RepositoryError(format!("todo {} in Redis: {e}", self.id));
        Ok(Todo::reconstitute(
            TodoId::new(self.id),
            Title::new(&self.title).map_err(|e| corrupt(e.to_string()))?,
            Description::new(&self.description).map_err(|e| corrupt(e.to_string()))?,
            self.completed,
            parse_time(&self.created_at).map_err(corrupt)?,
            parse_time(&self.updated_at).map_err(corrupt)?,
        ))
    }
}

fn parse_time(s: &str) -> Result<DateTime<Utc>, String> {
    DateTime::parse_from_rfc3339(s)
        .map(|t| t.with_timezone(&Utc))
        .map_err(|e| format!("bad timestamp {s:?}: {e}"))
}

fn redis_err(e: redis::RedisError) -> RepositoryError {
    RepositoryError(e.to_string())
}

fn decode(json: &str) -> Result<Todo, RepositoryError> {
    serde_json::from_str::<StoredTodo>(json)
        .map_err(|e| RepositoryError(format!("bad stored todo: {e}")))?
        .into_todo()
}

impl RedisTodoRepository {
    /// Connects immediately so a wrong URL fails at startup, not on the first request.
    pub fn connect(url: &str, prefix: &str) -> Result<Self, RepositoryError> {
        let client = redis::Client::open(url).map_err(redis_err)?;
        let conn = client.get_connection().map_err(redis_err)?;
        Ok(Self {
            conn: Mutex::new(conn),
            prefix: prefix.to_string(),
        })
    }

    fn key(&self, suffix: &str) -> String {
        format!("{}{suffix}", self.prefix)
    }

    fn todo_key(&self, id: TodoId) -> String {
        self.key(&format!("todo:{id}"))
    }
}

impl TodoRepository for RedisTodoRepository {
    fn next_id(&self) -> Result<TodoId, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        let id: u64 = conn.incr(self.key("next_id"), 1).map_err(redis_err)?;
        Ok(TodoId::new(id))
    }

    fn find_by_id(&self, id: TodoId) -> Result<Option<Todo>, RepositoryError> {
        let json: Option<String> = {
            let mut conn = self.conn.lock().unwrap();
            conn.get(self.todo_key(id)).map_err(redis_err)?
        };
        json.map(|j| decode(&j)).transpose()
    }

    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
        let values: Vec<Option<String>> = {
            let mut conn = self.conn.lock().unwrap();
            let ids: Vec<u64> = conn.zrange(self.key("ids"), 0, -1).map_err(redis_err)?;
            if ids.is_empty() {
                return Ok(Vec::new());
            }
            let keys: Vec<String> = ids
                .into_iter()
                .map(|id| self.todo_key(TodoId::new(id)))
                .collect();
            // Explicit MGET so a single key still returns a list.
            redis::cmd("MGET")
                .arg(&keys)
                .query(&mut *conn)
                .map_err(redis_err)?
        };
        values
            .into_iter()
            .flatten()
            .map(|json| decode(&json))
            .collect()
    }

    fn save(&self, todo: &Todo) -> Result<(), RepositoryError> {
        let json = serde_json::to_string(&StoredTodo::from(todo))
            .map_err(|e| RepositoryError(e.to_string()))?;
        let id = todo.id().value();
        let mut conn = self.conn.lock().unwrap();
        // MULTI/EXEC so the JSON and the index entry are written together.
        redis::pipe()
            .atomic()
            .set(self.todo_key(todo.id()), json)
            .ignore()
            .zadd(self.key("ids"), id, id)
            .ignore()
            .query::<()>(&mut *conn)
            .map_err(redis_err)
    }

    fn delete(&self, id: TodoId) -> Result<(), RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        redis::pipe()
            .atomic()
            .del(self.todo_key(id))
            .ignore()
            .zrem(self.key("ids"), id.value())
            .ignore()
            .query::<()>(&mut *conn)
            .map_err(redis_err)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    /// Connects to `REDIS_URL` (default localhost:6380) under a unique prefix.
    /// Returns None, and the test passes without checking, if Redis is not reachable.
    fn repo() -> Option<RedisTodoRepository> {
        let url = std::env::var("REDIS_URL").unwrap_or_else(|_| "redis://localhost:6380".into());
        let prefix = format!(
            "todos:rust:ddd:test:{}:{}:",
            std::process::id(),
            Utc::now().timestamp_nanos_opt().unwrap()
        );
        match RedisTodoRepository::connect(&url, &prefix) {
            Ok(r) => Some(r),
            Err(e) => {
                eprintln!("skipping Redis test, {url} not reachable: {e}");
                None
            }
        }
    }

    fn cleanup(repo: &RedisTodoRepository) {
        let mut conn = repo.conn.lock().unwrap();
        let keys: Vec<String> = conn.keys(format!("{}*", repo.prefix)).unwrap();
        if !keys.is_empty() {
            let _: () = conn.del(keys).unwrap();
        }
    }

    fn new_todo(id: TodoId, title: &str) -> Todo {
        let t = Utc.with_ymd_and_hms(2026, 11, 26, 10, 0, 0).unwrap();
        Todo::create(id, Title::new(title).unwrap(), Description::default(), t)
    }

    #[test]
    fn round_trip_and_order() {
        let Some(repo) = repo() else { return };
        let a = repo.next_id().unwrap();
        let b = repo.next_id().unwrap();
        assert_eq!((a, b), (TodoId::new(1), TodoId::new(2)));
        repo.save(&new_todo(b, "second")).unwrap();
        let mut first = new_todo(a, "first");
        first.complete(Utc.with_ymd_and_hms(2026, 11, 26, 11, 0, 0).unwrap());
        repo.save(&first).unwrap();

        let mut loaded = repo.find_by_id(a).unwrap().unwrap();
        assert!(loaded.is_completed());
        assert_eq!(loaded.title().as_str(), "first");
        assert_eq!(loaded.created_at(), first.created_at());
        assert_eq!(loaded.updated_at(), first.updated_at());
        assert!(loaded.take_events().is_empty(), "loading records no events");

        let ids: Vec<TodoId> = repo.find_all().unwrap().iter().map(Todo::id).collect();
        assert_eq!(ids, vec![a, b]);

        repo.delete(a).unwrap();
        assert!(repo.find_by_id(a).unwrap().is_none());
        assert_eq!(repo.find_all().unwrap().len(), 1);
        assert_eq!(repo.next_id().unwrap(), TodoId::new(3));
        cleanup(&repo);
    }
}
