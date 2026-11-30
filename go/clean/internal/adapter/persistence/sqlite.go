// Package persistence holds the database-backed implementations of the
// usecase.TodoRepository port: SQLite and Redis. Only this package and
// cmd/server import database libraries.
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

	"todos/clean/internal/entity"
	"todos/clean/internal/usecase"
)

const sqliteSchema = `
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
)`

// SQLiteTodoRepository stores todos in one SQLite table. AUTOINCREMENT makes
// SQLite remember the highest id ever used, so deleted ids are not reused,
// even after a restart.
type SQLiteTodoRepository struct {
	db *sql.DB
}

// OpenSQLite opens (or creates) the database file at path and creates the
// table if it is missing. Use ":memory:" for a throwaway database in tests.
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

func (r *SQLiteTodoRepository) List(ctx context.Context) ([]entity.Todo, error) {
	rows, err := r.db.QueryContext(ctx,
		`SELECT id, title, description, completed, created_at, updated_at FROM todos ORDER BY id`)
	if err != nil {
		return nil, err
	}
	// rows holds a connection from the pool until closed. defer closes it on
	// every return path, including the early error returns below; with a pool
	// of one connection, a leaked rows would block every later query.
	defer rows.Close()

	out := []entity.Todo{}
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

func (r *SQLiteTodoRepository) Get(ctx context.Context, id int64) (entity.Todo, error) {
	row := r.db.QueryRowContext(ctx,
		`SELECT id, title, description, completed, created_at, updated_at FROM todos WHERE id = ?`, id)
	t, err := scanTodo(row)
	if errors.Is(err, sql.ErrNoRows) {
		return entity.Todo{}, usecase.ErrTodoNotFound
	}
	return t, err
}

func (r *SQLiteTodoRepository) Create(ctx context.Context, t entity.Todo) (entity.Todo, error) {
	res, err := r.db.ExecContext(ctx,
		`INSERT INTO todos (title, description, completed, created_at, updated_at) VALUES (?, ?, ?, ?, ?)`,
		t.Title, t.Description, t.Completed, formatTime(t.CreatedAt), formatTime(t.UpdatedAt))
	if err != nil {
		return entity.Todo{}, err
	}
	id, err := res.LastInsertId()
	if err != nil {
		return entity.Todo{}, err
	}
	t.ID = id
	return t, nil
}

func (r *SQLiteTodoRepository) Update(ctx context.Context, t entity.Todo) error {
	res, err := r.db.ExecContext(ctx,
		`UPDATE todos SET title = ?, description = ?, completed = ?, created_at = ?, updated_at = ? WHERE id = ?`,
		t.Title, t.Description, t.Completed, formatTime(t.CreatedAt), formatTime(t.UpdatedAt), t.ID)
	if err != nil {
		return err
	}
	return requireOneRow(res)
}

func (r *SQLiteTodoRepository) Delete(ctx context.Context, id int64) error {
	res, err := r.db.ExecContext(ctx, `DELETE FROM todos WHERE id = ?`, id)
	if err != nil {
		return err
	}
	return requireOneRow(res)
}

func requireOneRow(res sql.Result) error {
	n, err := res.RowsAffected()
	if err != nil {
		return err
	}
	if n == 0 {
		return usecase.ErrTodoNotFound
	}
	return nil
}

// scanner is satisfied by both *sql.Row and *sql.Rows, so one function maps
// a row to an entity for Get and List.
type scanner interface {
	Scan(dest ...any) error
}

// scanTodo maps a row to entity.Todo: completed 0/1 to bool, RFC 3339 text
// to time.Time.
func scanTodo(s scanner) (entity.Todo, error) {
	var (
		t                    entity.Todo
		completed            int64
		createdAt, updatedAt string
	)
	if err := s.Scan(&t.ID, &t.Title, &t.Description, &completed, &createdAt, &updatedAt); err != nil {
		return entity.Todo{}, err
	}
	t.Completed = completed != 0
	var err error
	if t.CreatedAt, err = parseTime(createdAt); err != nil {
		return entity.Todo{}, err
	}
	if t.UpdatedAt, err = parseTime(updatedAt); err != nil {
		return entity.Todo{}, err
	}
	return t, nil
}

// Timestamps are stored as RFC 3339 UTC text with sub-second precision, so a
// todo reads back with the same time it was written with.
func formatTime(t time.Time) string { return t.UTC().Format(time.RFC3339Nano) }

func parseTime(s string) (time.Time, error) {
	t, err := time.Parse(time.RFC3339Nano, s)
	if err != nil {
		return time.Time{}, fmt.Errorf("parse stored timestamp %q: %w", s, err)
	}
	return t.UTC(), nil
}
