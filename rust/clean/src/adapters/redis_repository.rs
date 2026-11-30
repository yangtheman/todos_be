//! Interface adapter: implements the `TodoRepository` port over Redis (`redis` crate).
//!
//! Key layout from API.md, under a configurable prefix:
//! - `<prefix>next_id`   counter; `INCR` allocates an id
//! - `<prefix>todo:<id>` the todo as JSON, same shape as the API resource
//! - `<prefix>ids`       sorted set, member and score = id, so `ZRANGE` is id order

use crate::entities::Todo;
use crate::use_cases::{RepositoryError, TodoRepository};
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

/// Stored JSON. Kept separate from the entity so serde stays out of `entities`.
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
            id: t.id,
            title: t.title.clone(),
            description: t.description.clone(),
            completed: t.completed,
            created_at: t.created_at.to_rfc3339_opts(SecondsFormat::Secs, true),
            updated_at: t.updated_at.to_rfc3339_opts(SecondsFormat::Secs, true),
        }
    }
}

impl StoredTodo {
    fn into_todo(self) -> Result<Todo, RepositoryError> {
        Ok(Todo {
            id: self.id,
            title: self.title,
            description: self.description,
            completed: self.completed,
            created_at: parse_time(&self.created_at)?,
            updated_at: parse_time(&self.updated_at)?,
        })
    }
}

fn parse_time(s: &str) -> Result<DateTime<Utc>, RepositoryError> {
    DateTime::parse_from_rfc3339(s)
        .map(|t| t.with_timezone(&Utc))
        .map_err(|e| RepositoryError(format!("bad timestamp {s:?}: {e}")))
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

    fn todo_key(&self, id: u64) -> String {
        self.key(&format!("todo:{id}"))
    }
}

impl TodoRepository for RedisTodoRepository {
    fn next_id(&self) -> Result<u64, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        conn.incr(self.key("next_id"), 1).map_err(redis_err)
    }

    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        let ids: Vec<u64> = conn.zrange(self.key("ids"), 0, -1).map_err(redis_err)?;
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let keys: Vec<String> = ids.iter().map(|id| self.todo_key(*id)).collect();
        // Explicit MGET so a single key still returns a list.
        let values: Vec<Option<String>> = redis::cmd("MGET")
            .arg(&keys)
            .query(&mut *conn)
            .map_err(redis_err)?;
        values
            .into_iter()
            .flatten()
            .map(|json| decode(&json))
            .collect()
    }

    fn find_by_id(&self, id: u64) -> Result<Option<Todo>, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        let json: Option<String> = conn.get(self.todo_key(id)).map_err(redis_err)?;
        json.map(|j| decode(&j)).transpose()
    }

    fn save(&self, todo: Todo) -> Result<(), RepositoryError> {
        let json = serde_json::to_string(&StoredTodo::from(&todo))
            .map_err(|e| RepositoryError(e.to_string()))?;
        let mut conn = self.conn.lock().unwrap();
        // MULTI/EXEC so the JSON and the index entry are written together.
        redis::pipe()
            .atomic()
            .set(self.todo_key(todo.id), json)
            .ignore()
            .zadd(self.key("ids"), todo.id, todo.id)
            .ignore()
            .query::<()>(&mut *conn)
            .map_err(redis_err)
    }

    fn delete(&self, id: u64) -> Result<bool, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        let (deleted, _): (u64, u64) = redis::pipe()
            .atomic()
            .del(self.todo_key(id))
            .zrem(self.key("ids"), id)
            .query(&mut *conn)
            .map_err(redis_err)?;
        Ok(deleted > 0)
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
            "todos:rust:clean:test:{}:{}:",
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

    fn todo(id: u64, title: &str) -> Todo {
        let t = Utc.with_ymd_and_hms(2026, 11, 26, 10, 0, 0).unwrap();
        Todo::new(id, title.into(), String::new(), t)
    }

    #[test]
    fn round_trip_and_order() {
        let Some(repo) = repo() else { return };
        let a = repo.next_id().unwrap();
        let b = repo.next_id().unwrap();
        assert_eq!((a, b), (1, 2));
        repo.save(todo(b, "second")).unwrap();
        let mut first = todo(a, "first");
        repo.save(first.clone()).unwrap();
        first.completed = true;
        repo.save(first.clone()).unwrap();

        assert_eq!(repo.find_by_id(a).unwrap(), Some(first));
        let ids: Vec<u64> = repo.find_all().unwrap().iter().map(|t| t.id).collect();
        assert_eq!(ids, vec![a, b]);

        assert!(repo.delete(a).unwrap());
        assert!(!repo.delete(a).unwrap());
        assert_eq!(repo.find_by_id(a).unwrap(), None);
        assert_eq!(repo.find_all().unwrap().len(), 1);
        assert_eq!(repo.next_id().unwrap(), 3);
        cleanup(&repo);
    }
}
