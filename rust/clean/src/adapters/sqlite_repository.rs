//! Interface adapter: implements the `TodoRepository` port over SQLite (rusqlite).
//!
//! Rows map to `Todo` field by field: `completed` is stored as 0/1 and the
//! timestamps as RFC 3339 UTC text. The table is the one in API.md.

use crate::entities::Todo;
use crate::use_cases::{RepositoryError, TodoRepository};
use chrono::{DateTime, SecondsFormat, Utc};
use rusqlite::{Connection, OptionalExtension, Row, params};
use std::sync::Mutex;

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
);
-- The port allocates an id (next_id) before the todo is saved, so ids come
-- from this sequence table. AUTOINCREMENT keeps its high-water mark in
-- sqlite_sequence, so an id is never handed out twice, even after a restart.
CREATE TABLE IF NOT EXISTS todo_ids (
  id INTEGER PRIMARY KEY AUTOINCREMENT
);
";

const COLUMNS: &str = "id, title, description, completed, created_at, updated_at";

pub struct SqliteTodoRepository {
    // rusqlite's Connection is not Sync, so the Mutex lets one connection be
    // shared across request handlers.
    conn: Mutex<Connection>,
}

impl SqliteTodoRepository {
    /// Opens (or creates) the database file and creates the tables if missing.
    /// `":memory:"` gives a throwaway database for tests.
    pub fn open(path: &str) -> Result<Self, RepositoryError> {
        let conn = Connection::open(path).map_err(db_err)?;
        conn.execute_batch(SCHEMA).map_err(db_err)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }
}

fn db_err(e: rusqlite::Error) -> RepositoryError {
    RepositoryError(e.to_string())
}

fn to_text(t: DateTime<Utc>) -> String {
    t.to_rfc3339_opts(SecondsFormat::Secs, true)
}

fn from_text(idx: usize, s: &str) -> rusqlite::Result<DateTime<Utc>> {
    DateTime::parse_from_rfc3339(s)
        .map(|t| t.with_timezone(&Utc))
        .map_err(|e| {
            rusqlite::Error::FromSqlConversionFailure(idx, rusqlite::types::Type::Text, Box::new(e))
        })
}

fn row_to_todo(row: &Row<'_>) -> rusqlite::Result<Todo> {
    let id: i64 = row.get(0)?;
    let completed: i64 = row.get(3)?;
    let created_at: String = row.get(4)?;
    let updated_at: String = row.get(5)?;
    Ok(Todo {
        id: id as u64,
        title: row.get(1)?,
        description: row.get(2)?,
        completed: completed != 0,
        created_at: from_text(4, &created_at)?,
        updated_at: from_text(5, &updated_at)?,
    })
}

impl TodoRepository for SqliteTodoRepository {
    fn next_id(&self) -> Result<u64, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction().map_err(db_err)?;
        tx.execute("INSERT INTO todo_ids DEFAULT VALUES", [])
            .map_err(db_err)?;
        let id = tx.last_insert_rowid();
        // The row itself is not needed; sqlite_sequence remembers the value.
        tx.execute("DELETE FROM todo_ids WHERE id = ?1", params![id])
            .map_err(db_err)?;
        tx.commit().map_err(db_err)?;
        Ok(id as u64)
    }

    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn
            .prepare(&format!("SELECT {COLUMNS} FROM todos ORDER BY id"))
            .map_err(db_err)?;
        let rows = stmt.query_map([], row_to_todo).map_err(db_err)?;
        rows.collect::<rusqlite::Result<Vec<_>>>().map_err(db_err)
    }

    fn find_by_id(&self, id: u64) -> Result<Option<Todo>, RepositoryError> {
        let conn = self.conn.lock().unwrap();
        conn.query_row(
            &format!("SELECT {COLUMNS} FROM todos WHERE id = ?1"),
            params![id as i64],
            row_to_todo,
        )
        .optional()
        .map_err(db_err)
    }

    fn save(&self, todo: Todo) -> Result<(), RepositoryError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            &format!(
                "INSERT INTO todos ({COLUMNS}) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                 ON CONFLICT(id) DO UPDATE SET
                   title = excluded.title,
                   description = excluded.description,
                   completed = excluded.completed,
                   updated_at = excluded.updated_at"
            ),
            params![
                todo.id as i64,
                todo.title,
                todo.description,
                todo.completed as i64,
                to_text(todo.created_at),
                to_text(todo.updated_at),
            ],
        )
        .map_err(db_err)?;
        Ok(())
    }

    fn delete(&self, id: u64) -> Result<bool, RepositoryError> {
        let conn = self.conn.lock().unwrap();
        let n = conn
            .execute("DELETE FROM todos WHERE id = ?1", params![id as i64])
            .map_err(db_err)?;
        Ok(n > 0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    fn todo(id: u64, title: &str) -> Todo {
        let t = Utc.with_ymd_and_hms(2026, 11, 26, 10, 0, 0).unwrap();
        Todo::new(id, title.into(), "2% please".into(), t)
    }

    #[test]
    fn save_find_update_delete() {
        let repo = SqliteTodoRepository::open(":memory:").unwrap();
        let id = repo.next_id().unwrap();
        assert_eq!(id, 1);
        let mut t = todo(id, "Buy milk");
        repo.save(t.clone()).unwrap();
        assert_eq!(repo.find_by_id(id).unwrap(), Some(t.clone()));

        t.completed = true;
        t.title = "Buy oat milk".into();
        t.updated_at = Utc.with_ymd_and_hms(2026, 11, 26, 11, 0, 0).unwrap();
        repo.save(t.clone()).unwrap();
        assert_eq!(repo.find_by_id(id).unwrap(), Some(t));

        assert!(repo.delete(id).unwrap());
        assert!(!repo.delete(id).unwrap());
        assert_eq!(repo.find_by_id(id).unwrap(), None);
    }

    #[test]
    fn find_all_is_ordered_by_id() {
        let repo = SqliteTodoRepository::open(":memory:").unwrap();
        let a = repo.next_id().unwrap();
        let b = repo.next_id().unwrap();
        repo.save(todo(b, "second")).unwrap();
        repo.save(todo(a, "first")).unwrap();
        let ids: Vec<u64> = repo.find_all().unwrap().iter().map(|t| t.id).collect();
        assert_eq!(ids, vec![a, b]);
    }

    #[test]
    fn ids_are_not_reused_across_reopen() {
        let path = std::env::temp_dir().join(format!(
            "todos_clean_test_{}_{}.db",
            std::process::id(),
            Utc::now().timestamp_nanos_opt().unwrap()
        ));
        let path = path.to_str().unwrap().to_string();
        {
            let repo = SqliteTodoRepository::open(&path).unwrap();
            let id = repo.next_id().unwrap();
            repo.save(todo(id, "Buy milk")).unwrap();
            assert!(repo.delete(id).unwrap());
        }
        let repo = SqliteTodoRepository::open(&path).unwrap();
        assert_eq!(repo.next_id().unwrap(), 2);
        drop(repo);
        let _ = std::fs::remove_file(&path);
    }
}
