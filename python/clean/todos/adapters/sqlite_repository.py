"""Interface adapter: SQLite implementation of the TodoRepository port (stdlib sqlite3)."""

import sqlite3
import threading
from datetime import UTC, datetime

from todos.entities.todo import Todo

_SCHEMA = """
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
)
"""
_COLUMNS = "id, title, description, completed, created_at, updated_at"
_TIME_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


class SqliteTodoRepository:
    """One connection shared by all request threads, serialized by a lock.

    sqlite3 connections refuse cross-thread use by default; check_same_thread=False
    lifts that, and the lock makes it safe.
    """

    def __init__(self, path: str) -> None:
        # isolation_level=None: autocommit, with explicit BEGIN where a step needs two statements.
        self._conn = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        self._lock = threading.Lock()
        with self._lock:
            self._conn.execute(_SCHEMA)

    def next_id(self) -> int:
        # The port allocates the id before the row exists, so bump the AUTOINCREMENT
        # counter that SQLite keeps in sqlite_sequence. add() then inserts with this id.
        # The counter only grows, so ids are never reused, even across restarts.
        with self._lock:
            self._conn.execute("BEGIN IMMEDIATE")
            try:
                cur = self._conn.execute("UPDATE sqlite_sequence SET seq = seq + 1 WHERE name = 'todos'")
                if cur.rowcount == 0:
                    self._conn.execute("INSERT INTO sqlite_sequence (name, seq) VALUES ('todos', 1)")
                (seq,) = self._conn.execute("SELECT seq FROM sqlite_sequence WHERE name = 'todos'").fetchone()
                self._conn.execute("COMMIT")
            except BaseException:
                self._conn.execute("ROLLBACK")
                raise
            return seq

    def add(self, todo: Todo) -> None:
        with self._lock:
            self._conn.execute(f"INSERT INTO todos ({_COLUMNS}) VALUES (?, ?, ?, ?, ?, ?)", _to_row(todo))

    def get(self, id: int) -> Todo | None:
        with self._lock:
            row = self._conn.execute(f"SELECT {_COLUMNS} FROM todos WHERE id = ?", (id,)).fetchone()
        return _from_row(row) if row else None

    def list(self) -> list[Todo]:
        with self._lock:
            rows = self._conn.execute(f"SELECT {_COLUMNS} FROM todos ORDER BY id").fetchall()
        return [_from_row(r) for r in rows]

    def update(self, todo: Todo) -> bool:
        id, title, description, completed, _, updated_at = _to_row(todo)
        with self._lock:
            cur = self._conn.execute(
                "UPDATE todos SET title = ?, description = ?, completed = ?, updated_at = ? WHERE id = ?",
                (title, description, completed, updated_at, id),
            )
        return cur.rowcount > 0

    def delete(self, id: int) -> bool:
        with self._lock:
            cur = self._conn.execute("DELETE FROM todos WHERE id = ?", (id,))
        return cur.rowcount > 0

    def close(self) -> None:
        with self._lock:
            self._conn.close()


def _to_row(todo: Todo) -> tuple[int, str, str, int, str, str]:
    return (
        todo.id,
        todo.title,
        todo.description,
        int(todo.completed),
        todo.created_at.astimezone(UTC).strftime(_TIME_FORMAT),
        todo.updated_at.astimezone(UTC).strftime(_TIME_FORMAT),
    )


def _from_row(row: tuple[int, str, str, int, str, str]) -> Todo:
    id, title, description, completed, created_at, updated_at = row
    return Todo(id, title, description, bool(completed), _parse_time(created_at), _parse_time(updated_at))


def _parse_time(value: str) -> datetime:
    return datetime.strptime(value, _TIME_FORMAT).replace(tzinfo=UTC)
