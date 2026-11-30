#include "todo/infrastructure/persistence/sqlite_todo_repository.hpp"

#include <sqlite3.h>

#include <string_view>

#include "todo/infrastructure/persistence/storage_error.hpp"
#include "todo/infrastructure/persistence/todo_record.hpp"

namespace todo::infrastructure {
namespace {

using domain::Todo;
using domain::TodoId;

// todos matches API.md. The domain asks for an id before the aggregate
// exists (next_id), so ids come from todo_ids: AUTOINCREMENT there never
// hands out the same rowid twice, even after the row is deleted.
constexpr const char* kSchema = R"(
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
);)";

constexpr const char* kColumns = "id, title, description, completed, created_at, updated_at";

[[noreturn]] void fail(sqlite3* db, std::string_view what) {
    throw StorageError("sqlite: " + std::string(what) + ": " + sqlite3_errmsg(db));
}

// Owns one prepared statement and finalizes it on scope exit, including when
// an exception unwinds the stack.
class Statement {
public:
    Statement(sqlite3* db, std::string_view sql) : db_(db) {
        if (sqlite3_prepare_v2(db, sql.data(), static_cast<int>(sql.size()), &stmt_, nullptr) !=
            SQLITE_OK) {
            fail(db, "prepare");
        }
    }
    ~Statement() { sqlite3_finalize(stmt_); }
    Statement(const Statement&) = delete;
    Statement& operator=(const Statement&) = delete;

    // Placeholders are numbered from 1.
    void bind(int i, std::int64_t v) { check(sqlite3_bind_int64(stmt_, i, v)); }
    void bind(int i, const std::string& v) {
        // SQLITE_TRANSIENT makes SQLite copy the text, so `v` may go away.
        check(sqlite3_bind_text(stmt_, i, v.data(), static_cast<int>(v.size()), SQLITE_TRANSIENT));
    }

    // True if a row is ready to read, false when the statement is done.
    bool step() {
        const int rc = sqlite3_step(stmt_);
        if (rc == SQLITE_ROW) return true;
        if (rc == SQLITE_DONE) return false;
        fail(db_, "step");
    }

    std::int64_t int_column(int i) const { return sqlite3_column_int64(stmt_, i); }
    std::string text_column(int i) const {
        const auto* text = reinterpret_cast<const char*>(sqlite3_column_text(stmt_, i));
        return text == nullptr ? std::string() : std::string(text, sqlite3_column_bytes(stmt_, i));
    }

    // Row -> aggregate, for queries that select kColumns in order.
    Todo todo() const {
        return restore_todo(int_column(0), text_column(1), text_column(2), int_column(3) != 0,
                            parse_timestamp(text_column(4)), parse_timestamp(text_column(5)));
    }

private:
    void check(int rc) {
        if (rc != SQLITE_OK) fail(db_, "bind");
    }

    sqlite3* db_;
    sqlite3_stmt* stmt_ = nullptr;
};

}  // namespace

void SqliteTodoRepository::Close::operator()(sqlite3* db) const { sqlite3_close_v2(db); }

SqliteTodoRepository::SqliteTodoRepository(const std::string& path) {
    sqlite3* raw = nullptr;
    const int rc = sqlite3_open_v2(path.c_str(), &raw, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE,
                                   nullptr);
    db_.reset(raw);  // sqlite3_open_v2 can return a handle even on failure; free it either way
    if (rc != SQLITE_OK) fail(raw, "open " + path);
    sqlite3_busy_timeout(raw, 5000);  // wait for another process's write lock instead of failing
    if (sqlite3_exec(raw, kSchema, nullptr, nullptr, nullptr) != SQLITE_OK) fail(raw, "create tables");
}

TodoId SqliteTodoRepository::next_id() {
    std::lock_guard lock(mu_);
    Statement insert(db_.get(), "INSERT INTO todo_ids DEFAULT VALUES");
    insert.step();
    const std::int64_t id = sqlite3_last_insert_rowid(db_.get());
    // Only the counter in sqlite_sequence matters; drop the row so the table stays empty.
    Statement drop(db_.get(), "DELETE FROM todo_ids WHERE id = ?");
    drop.bind(1, id);
    drop.step();
    return TodoId(id);
}

std::optional<Todo> SqliteTodoRepository::find_by_id(TodoId id) const {
    std::lock_guard lock(mu_);
    Statement st(db_.get(), std::string("SELECT ") + kColumns + " FROM todos WHERE id = ?");
    st.bind(1, id.value());
    if (!st.step()) return std::nullopt;
    return st.todo();
}

std::vector<Todo> SqliteTodoRepository::find_all() const {
    std::lock_guard lock(mu_);
    Statement st(db_.get(), std::string("SELECT ") + kColumns + " FROM todos ORDER BY id");
    std::vector<Todo> out;
    while (st.step()) out.push_back(st.todo());
    return out;
}

void SqliteTodoRepository::save(const Todo& todo) {
    std::lock_guard lock(mu_);
    // Upsert: insert a new aggregate, or replace the row with the same id.
    Statement st(db_.get(),
                 "INSERT INTO todos (id, title, description, completed, created_at, updated_at) "
                 "VALUES (?, ?, ?, ?, ?, ?) "
                 "ON CONFLICT(id) DO UPDATE SET title = excluded.title, "
                 "description = excluded.description, completed = excluded.completed, "
                 "created_at = excluded.created_at, updated_at = excluded.updated_at");
    st.bind(1, todo.id().value());
    st.bind(2, todo.title().value());
    st.bind(3, todo.description().value());
    st.bind(4, std::int64_t{todo.is_completed() ? 1 : 0});
    st.bind(5, format_timestamp(todo.created_at()));
    st.bind(6, format_timestamp(todo.updated_at()));
    st.step();
}

void SqliteTodoRepository::remove(TodoId id) {
    std::lock_guard lock(mu_);
    Statement st(db_.get(), "DELETE FROM todos WHERE id = ?");
    st.bind(1, id.value());
    st.step();
}

}  // namespace todo::infrastructure
