// Adapter: implements the TodoRepository port with SQLite through Node's built-in node:sqlite.
// Maps rows to Todo entities and back; nothing outside this file sees SQL or row shapes.
import { DatabaseSync, type StatementSync } from 'node:sqlite';
import { Todo } from '../../entities/todo.ts';
import type { TodoRepository } from '../../usecases/todo_repository.ts';

type TodoRow = {
  id: number;
  title: string;
  description: string;
  completed: number;
  created_at: string;
  updated_at: string;
};

const SCHEMA = `
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
);
-- The port draws an id (nextId) before the row exists, so ids come from this one-row
-- counter instead of AUTOINCREMENT. It only grows, so ids are never reused.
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

  async nextId(): Promise<number> {
    const row = this.#nextId.get() as { last_id: number };
    return row.last_id;
  }

  async findAll(): Promise<Todo[]> {
    return (this.#findAll.all() as TodoRow[]).map(toTodo);
  }

  async findById(id: number): Promise<Todo | undefined> {
    const row = this.#findById.get(id) as TodoRow | undefined;
    return row && toTodo(row);
  }

  async save(todo: Todo): Promise<void> {
    this.#upsert.run(toRow(todo));
  }

  async delete(id: number): Promise<boolean> {
    return this.#delete.run(id).changes > 0;
  }

  close(): void {
    this.#db.close();
  }
}

function toRow(todo: Todo): TodoRow {
  return {
    id: todo.id,
    title: todo.title,
    description: todo.description,
    completed: todo.completed ? 1 : 0,
    created_at: todo.createdAt.toISOString(),
    updated_at: todo.updatedAt.toISOString(),
  };
}

// Rebuilds the entity through its public API: create() sets id, title, description and
// createdAt; update() sets completed and updatedAt.
function toTodo(row: TodoRow): Todo {
  const todo = Todo.create(() => row.id, row.title, row.description, new Date(row.created_at));
  todo.update({ completed: row.completed === 1 }, new Date(row.updated_at));
  return todo;
}
