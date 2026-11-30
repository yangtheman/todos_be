//! SQLite implementation of the domain's `TodoRepository` (rusqlite).
//!
//! A row maps to the `Todo` aggregate: `title` and `description` are rebuilt
//! through the value-object constructors, `completed` is 0/1, timestamps are
//! RFC 3339 UTC text. Loading uses `Todo::reconstitute`, so no events are
//! recorded. The table is the one in API.md.

use crate::todo::domain::{Description, RepositoryError, Title, Todo, TodoId, TodoRepository};
use chrono::{DateTime, SecondsFormat, Utc};
use rusqlite::{Connection, OptionalExtension, params};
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
-- The repository hands out an id (next_id) before the aggregate is saved, so
-- ids come from this sequence table. AUTOINCREMENT keeps its high-water mark
-- in sqlite_sequence, so an id is never handed out twice, even after a restart.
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

/// A row as stored, before it is turned back into an aggregate.
struct Row {
    id: i64,
    title: String,
    description: String,
    completed: i64,
    created_at: String,
    updated_at: String,
}

impl Row {
    fn read(r: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        Ok(Self {
            id: r.get(0)?,
            title: r.get(1)?,
            description: r.get(2)?,
            completed: r.get(3)?,
            created_at: r.get(4)?,
            updated_at: r.get(5)?,
        })
    }

    fn into_todo(self) -> Result<Todo, RepositoryError> {
        let corrupt = |e: String| RepositoryError(format!("todo {} in database: {e}", self.id));
        Ok(Todo::reconstitute(
            TodoId::new(self.id as u64),
            Title::new(&self.title).map_err(|e| corrupt(e.to_string()))?,
            Description::new(&self.description).map_err(|e| corrupt(e.to_string()))?,
            self.completed != 0,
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

fn to_text(t: DateTime<Utc>) -> String {
    t.to_rfc3339_opts(SecondsFormat::Secs, true)
}

fn db_err(e: rusqlite::Error) -> RepositoryError {
    RepositoryError(e.to_string())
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

impl TodoRepository for SqliteTodoRepository {
    fn next_id(&self) -> Result<TodoId, RepositoryError> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction().map_err(db_err)?;
        tx.execute("INSERT INTO todo_ids DEFAULT VALUES", [])
            .map_err(db_err)?;
        let id = tx.last_insert_rowid();
        // The row itself is not needed; sqlite_sequence remembers the value.
        tx.execute("DELETE FROM todo_ids WHERE id = ?1", params![id])
            .map_err(db_err)?;
        tx.commit().map_err(db_err)?;
        Ok(TodoId::new(id as u64))
    }

    fn find_by_id(&self, id: TodoId) -> Result<Option<Todo>, RepositoryError> {
        let row = {
            let conn = self.conn.lock().unwrap();
            conn.query_row(
                &format!("SELECT {COLUMNS} FROM todos WHERE id = ?1"),
                params![id.value() as i64],
                Row::read,
            )
            .optional()
            .map_err(db_err)?
        };
        row.map(Row::into_todo).transpose()
    }

    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
        let rows = {
            let conn = self.conn.lock().unwrap();
            let mut stmt = conn
                .prepare(&format!("SELECT {COLUMNS} FROM todos ORDER BY id"))
                .map_err(db_err)?;
            stmt.query_map([], Row::read)
                .map_err(db_err)?
                .collect::<rusqlite::Result<Vec<_>>>()
                .map_err(db_err)?
        };
        rows.into_iter().map(Row::into_todo).collect()
    }

    fn save(&self, todo: &Todo) -> Result<(), RepositoryError> {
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
                todo.id().value() as i64,
                todo.title().as_str(),
                todo.description().as_str(),
                todo.is_completed() as i64,
                to_text(todo.created_at()),
                to_text(todo.updated_at()),
            ],
        )
        .map_err(db_err)?;
        Ok(())
    }

    fn delete(&self, id: TodoId) -> Result<(), RepositoryError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "DELETE FROM todos WHERE id = ?1",
            params![id.value() as i64],
        )
        .map_err(db_err)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    fn at(hour: u32) -> DateTime<Utc> {
        Utc.with_ymd_and_hms(2026, 11, 26, hour, 0, 0).unwrap()
    }

    fn new_todo(id: TodoId, title: &str) -> Todo {
        Todo::create(
            id,
            Title::new(title).unwrap(),
            Description::new("2% please").unwrap(),
            at(10),
        )
    }

    fn snapshot(t: &Todo) -> (TodoId, String, String, bool, DateTime<Utc>, DateTime<Utc>) {
        (
            t.id(),
            t.title().as_str().into(),
            t.description().as_str().into(),
            t.is_completed(),
            t.created_at(),
            t.updated_at(),
        )
    }

    #[test]
    fn save_load_update_delete() {
        let repo = SqliteTodoRepository::open(":memory:").unwrap();
        let id = repo.next_id().unwrap();
        assert_eq!(id, TodoId::new(1));
        let mut todo = new_todo(id, "Buy milk");
        repo.save(&todo).unwrap();

        todo.complete(at(11));
        todo.rename(Title::new("Buy oat milk").unwrap(), at(11));
        repo.save(&todo).unwrap();

        let mut loaded = repo.find_by_id(id).unwrap().unwrap();
        assert_eq!(snapshot(&loaded), snapshot(&todo));
        assert!(loaded.take_events().is_empty(), "loading records no events");

        repo.delete(id).unwrap();
        assert!(repo.find_by_id(id).unwrap().is_none());
    }

    #[test]
    fn find_all_is_ordered_by_id() {
        let repo = SqliteTodoRepository::open(":memory:").unwrap();
        let a = repo.next_id().unwrap();
        let b = repo.next_id().unwrap();
        repo.save(&new_todo(b, "second")).unwrap();
        repo.save(&new_todo(a, "first")).unwrap();
        let ids: Vec<TodoId> = repo.find_all().unwrap().iter().map(Todo::id).collect();
        assert_eq!(ids, vec![a, b]);
    }

    #[test]
    fn ids_are_not_reused_across_reopen() {
        let path = std::env::temp_dir().join(format!(
            "todos_ddd_test_{}_{}.db",
            std::process::id(),
            Utc::now().timestamp_nanos_opt().unwrap()
        ));
        let path = path.to_str().unwrap().to_string();
        {
            let repo = SqliteTodoRepository::open(&path).unwrap();
            let id = repo.next_id().unwrap();
            repo.save(&new_todo(id, "Buy milk")).unwrap();
            repo.delete(id).unwrap();
        }
        let repo = SqliteTodoRepository::open(&path).unwrap();
        assert_eq!(repo.next_id().unwrap(), TodoId::new(2));
        drop(repo);
        let _ = std::fs::remove_file(&path);
    }
}
