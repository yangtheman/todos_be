require "sqlite3"
require "time"
require "todo/domain/todo"
require "todo/domain/todo_repository"

module Todo
  module Infrastructure
    # Domain::TodoRepository backed by a SQLite file (schema in API.md).
    # One connection is shared by Puma's threads, so every statement runs under
    # one Mutex. Rows are mapped to and from the Todo aggregate here.
    class SqliteTodoRepository
      include Domain::TodoRepository

      # `todos` is the table from API.md. The port hands out ids before saving
      # (next_id, then save), so ids come from a one-row sequence table instead
      # of AUTOINCREMENT. The counter only grows, so ids are never reused.
      SCHEMA = <<~SQL
        CREATE TABLE IF NOT EXISTS todos (
          id          INTEGER PRIMARY KEY AUTOINCREMENT,
          title       TEXT    NOT NULL,
          description TEXT    NOT NULL DEFAULT '',
          completed   INTEGER NOT NULL DEFAULT 0,
          created_at  TEXT    NOT NULL,
          updated_at  TEXT    NOT NULL
        );
        CREATE TABLE IF NOT EXISTS todo_id_sequence (
          id      INTEGER PRIMARY KEY CHECK (id = 1),
          last_id INTEGER NOT NULL
        );
      SQL

      COLUMNS = "id, title, description, completed, created_at, updated_at".freeze

      def initialize(path)
        @mutex = Mutex.new
        @db = SQLite3::Database.new(path)
        @db.busy_timeout = 5000
        @db.execute_batch(SCHEMA)
      end

      def next_id
        value = @mutex.synchronize do
          @db.get_first_value(<<~SQL)
            INSERT INTO todo_id_sequence (id, last_id) VALUES (1, 1)
            ON CONFLICT (id) DO UPDATE SET last_id = last_id + 1
            RETURNING last_id
          SQL
        end
        Domain::TodoId.new(value)
      end

      def find_by_id(id)
        row = @mutex.synchronize { @db.get_first_row("SELECT #{COLUMNS} FROM todos WHERE id = ?", [id.value]) }
        row && to_aggregate(row)
      end

      def find_all
        rows = @mutex.synchronize { @db.execute("SELECT #{COLUMNS} FROM todos ORDER BY id") }
        rows.map { to_aggregate(it) }
      end

      def save(todo)
        @mutex.synchronize do
          @db.execute(<<~SQL, to_row(todo))
            INSERT INTO todos (#{COLUMNS}) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO UPDATE SET
              title = excluded.title,
              description = excluded.description,
              completed = excluded.completed,
              updated_at = excluded.updated_at
          SQL
        end
        nil
      end

      def delete(id)
        @mutex.synchronize { @db.execute("DELETE FROM todos WHERE id = ?", [id.value]) }
        nil
      end

      def close = @mutex.synchronize { @db.close }

      private

      def to_row(todo)
        [todo.id.value, todo.title.value, todo.description.value, todo.completed? ? 1 : 0,
         todo.created_at.utc.iso8601, todo.updated_at.utc.iso8601]
      end

      # Todo.reconstitute rebuilds the aggregate without recording TodoCreated:
      # loading a stored todo is not a creation.
      def to_aggregate((id, title, description, completed, created_at, updated_at))
        Domain::Todo.reconstitute(
                          id: Domain::TodoId.new(id),
                          title: Domain::Title.new(title),
                          description: Domain::Description.new(description),
                          completed: completed == 1,
                          created_at: Time.iso8601(created_at),
                          updated_at: Time.iso8601(updated_at))
      end
    end
  end
end
