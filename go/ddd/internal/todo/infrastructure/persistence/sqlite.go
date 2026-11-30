// Package persistence holds the database-backed implementations of
// domain.TodoRepository: SQLite and Redis. Only this package and cmd/server
// import database libraries.
package persistence

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	// database/sql is a driver-agnostic interface: it defines DB, Rows, Tx and
	// so on, but cannot talk to any database by itself. Drivers register
	// themselves by name in their init function. The blank import (_) runs that
	// init without using any exported name, so sql.Open("sqlite", ...) works.
	_ "modernc.org/sqlite"

	"todos/ddd/internal/todo/domain"
)

// The todos table matches API.md. The repository hands out ids in NextID,
// before the aggregate exists, so a second table, todo_ids, allocates them.
// AUTOINCREMENT makes SQLite remember the highest id ever issued, so ids are
// never reused, even after rows are deleted or the server restarts.
const sqliteSchema = `
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
);
CREATE TABLE IF NOT EXISTS todo_ids (
  id INTEGER PRIMARY KEY AUTOINCREMENT
);`

// SQLiteTodoRepository satisfies domain.TodoRepository without naming it.
type SQLiteTodoRepository struct {
	db *sql.DB
}

// OpenSQLite opens (or creates) the database file at path and creates the
// tables if they are missing. Use ":memory:" for a throwaway database in tests.
func OpenSQLite(ctx context.Context, path string) (*SQLiteTodoRepository, error) {
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, fmt.Errorf("open sqlite %q: %w", path, err)
	}
	// sql.DB is a connection pool. SQLite allows one writer at a time, and each
	// ":memory:" connection is a separate database, so one connection avoids
	// both "database is locked" errors and tables vanishing between calls.
	db.SetMaxOpenConns(1)
	if _, err := db.ExecContext(ctx, sqliteSchema); err != nil {
		db.Close()
		return nil, fmt.Errorf("create schema: %w", err)
	}
	return &SQLiteTodoRepository{db: db}, nil
}

func (r *SQLiteTodoRepository) Close() error { return r.db.Close() }

// Every method passes ctx to the *Context variant of the sql call, so a
// cancelled request or a timeout stops the query instead of letting it run on.

func (r *SQLiteTodoRepository) NextID(ctx context.Context) (domain.TodoID, error) {
	res, err := r.db.ExecContext(ctx, `INSERT INTO todo_ids DEFAULT VALUES`)
	if err != nil {
		return 0, err
	}
	id, err := res.LastInsertId()
	if err != nil {
		return 0, err
	}
	// Only the AUTOINCREMENT counter matters, so drop older rows.
	if _, err := r.db.ExecContext(ctx, `DELETE FROM todo_ids WHERE id < ?`, id); err != nil {
		return 0, err
	}
	return domain.TodoID(id), nil
}

func (r *SQLiteTodoRepository) FindByID(ctx context.Context, id domain.TodoID) (*domain.Todo, error) {
	row := r.db.QueryRowContext(ctx,
		`SELECT id, title, description, completed, created_at, updated_at FROM todos WHERE id = ?`, int64(id))
	t, err := scanTodo(row)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, domain.ErrTodoNotFound
	}
	return t, err
}

func (r *SQLiteTodoRepository) FindAll(ctx context.Context) ([]*domain.Todo, error) {
	rows, err := r.db.QueryContext(ctx,
		`SELECT id, title, description, completed, created_at, updated_at FROM todos ORDER BY id`)
	if err != nil {
		return nil, err
	}
	// rows holds a connection from the pool until closed. defer closes it on
	// every return path, including the early error returns below; with a pool
	// of one connection, a leaked rows would block every later query.
	defer rows.Close()

	out := []*domain.Todo{}
	for rows.Next() {
		t, err := scanTodo(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	// rows.Next returns false on both "no more rows" and a read error;
	// rows.Err tells them apart.
	return out, rows.Err()
}

// Save inserts a new aggregate or overwrites an existing one (an upsert).
func (r *SQLiteTodoRepository) Save(ctx context.Context, t *domain.Todo) error {
	_, err := r.db.ExecContext(ctx, `
INSERT INTO todos (id, title, description, completed, created_at, updated_at)
VALUES (?, ?, ?, ?, ?, ?)
ON CONFLICT(id) DO UPDATE SET
  title = excluded.title,
  description = excluded.description,
  completed = excluded.completed,
  created_at = excluded.created_at,
  updated_at = excluded.updated_at`,
		int64(t.ID()), t.Title().String(), t.Description().String(), t.Completed(),
		formatTime(t.CreatedAt()), formatTime(t.UpdatedAt()))
	return err
}

func (r *SQLiteTodoRepository) Delete(ctx context.Context, id domain.TodoID) error {
	res, err := r.db.ExecContext(ctx, `DELETE FROM todos WHERE id = ?`, int64(id))
	if err != nil {
		return err
	}
	n, err := res.RowsAffected()
	if err != nil {
		return err
	}
	if n == 0 {
		return domain.ErrTodoNotFound
	}
	return nil
}

// scanner is satisfied by both *sql.Row and *sql.Rows, so one function maps
// a row for FindByID and FindAll.
type scanner interface {
	Scan(dest ...any) error
}

// scanTodo maps a row to the aggregate. Title and description go back through
// their value-object constructors, so a corrupted row cannot produce an
// invalid aggregate.
func scanTodo(s scanner) (*domain.Todo, error) {
	var (
		id                   int64
		title, description   string
		completed            int64
		createdAt, updatedAt string
	)
	if err := s.Scan(&id, &title, &description, &completed, &createdAt, &updatedAt); err != nil {
		return nil, err
	}
	return restore(id, title, description, completed != 0, createdAt, updatedAt)
}

func restore(id int64, title, description string, completed bool, createdAt, updatedAt string) (*domain.Todo, error) {
	t, err := domain.NewTitle(title)
	if err != nil {
		return nil, fmt.Errorf("stored todo %d: %w", id, err)
	}
	d, err := domain.NewDescription(description)
	if err != nil {
		return nil, fmt.Errorf("stored todo %d: %w", id, err)
	}
	c, err := parseTime(createdAt)
	if err != nil {
		return nil, err
	}
	u, err := parseTime(updatedAt)
	if err != nil {
		return nil, err
	}
	return domain.RestoreTodo(domain.TodoID(id), t, d, completed, c, u), nil
}

// Timestamps are stored as RFC 3339 UTC text with sub-second precision, so an
// aggregate reads back with the same time it was saved with.
func formatTime(t time.Time) string { return t.UTC().Format(time.RFC3339Nano) }

func parseTime(s string) (time.Time, error) {
	t, err := time.Parse(time.RFC3339Nano, s)
	if err != nil {
		return time.Time{}, fmt.Errorf("parse stored timestamp %q: %w", s, err)
	}
	return t.UTC(), nil
}
