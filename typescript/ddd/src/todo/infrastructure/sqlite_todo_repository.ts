// Repository implementation backed by SQLite through Node's built-in node:sqlite.
// Maps rows to Todo aggregates and back; nothing outside this file sees SQL.
import { DatabaseSync, type StatementSync } from 'node:sqlite';
import type { Todo } from '../domain/todo.ts';
import type { TodoRepository } from '../domain/todo_repository.ts';
import { TodoId } from '../domain/value_objects.ts';
import { fromRecord, toRecord, type TodoRecord } from './todo_record.ts';

// SQLite has no boolean type; completed is stored as 0/1.
type TodoRow = Omit<TodoRecord, 'completed'> & { completed: number };

const SCHEMA = `
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
);
-- The repository hands out an id (nextId) before the aggregate is saved, so ids come from
-- this one-row counter instead of AUTOINCREMENT. It only grows, so ids are never reused.
CREATE TABLE IF NOT EXISTS todo_id_seq (
  id      INTEGER PRIMARY KEY CHECK (id = 1),
  last_id INTEGER NOT NULL
);
INSERT OR IGNORE INTO todo_id_seq (id, last_id) VALUES (1, 0);
`;

export class SqliteTodoRepository implements TodoRepository {
  #db: DatabaseSync;
  #nextId: StatementSync;
  #findAll: StatementSync;
  #findById: StatementSync;
  #upsert: StatementSync;
  #delete: StatementSync;

  // path is a file path or ':memory:'. Creates the tables if they don't exist.
  constructor(path: string) {
    this.#db = new DatabaseSync(path);
    this.#db.exec(SCHEMA);
    this.#nextId = this.#db.prepare('UPDATE todo_id_seq SET last_id = last_id + 1 WHERE id = 1 RETURNING last_id');
    this.#findAll = this.#db.prepare('SELECT * FROM todos ORDER BY id');
    this.#findById = this.#db.prepare('SELECT * FROM todos WHERE id = ?');
    this.#upsert = this.#db.prepare(`
      INSERT INTO todos (id, title, description, completed, created_at, updated_at)
      VALUES (:id, :title, :description, :completed, :created_at, :updated_at)
      ON CONFLICT (id) DO UPDATE SET
        title = excluded.title,
        description = excluded.description,
        completed = excluded.completed,
        updated_at = excluded.updated_at`);
    this.#delete = this.#db.prepare('DELETE FROM todos WHERE id = ?');
  }

  async nextId(): Promise<TodoId> {
    const row = this.#nextId.get() as { last_id: number };
    return new TodoId(row.last_id);
  }

  async findById(id: TodoId): Promise<Todo | undefined> {
    const row = this.#findById.get(id.value) as TodoRow | undefined;
    return row && fromRow(row);
  }

  async findAll(): Promise<Todo[]> {
    return (this.#findAll.all() as TodoRow[]).map(fromRow);
  }

  async save(todo: Todo): Promise<void> {
    const record = toRecord(todo);
    this.#upsert.run({ ...record, completed: record.completed ? 1 : 0 });
  }

  async delete(id: TodoId): Promise<void> {
    this.#delete.run(id.value);
  }

  close(): void {
    this.#db.close();
  }
}

function fromRow(row: TodoRow): Todo {
  return fromRecord({ ...row, completed: row.completed === 1 });
}
