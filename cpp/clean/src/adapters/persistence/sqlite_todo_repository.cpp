#include "adapters/persistence/sqlite_todo_repository.hpp"

#include <sqlite3.h>

#include <string_view>

#include "adapters/persistence/storage_error.hpp"
#include "adapters/persistence/todo_record.hpp"

namespace {

constexpr const char* kSchema = R"(
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT    NOT NULL,
  updated_at  TEXT    NOT NULL
))";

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

    // Row -> entity, for queries that select kColumns in order.
    Todo todo() const {
        Todo t;
        t.id = int_column(0);
        t.title = text_column(1);
        t.description = text_column(2);
        t.completed = int_column(3) != 0;
        t.created_at = parse_timestamp(text_column(4));
        t.updated_at = parse_timestamp(text_column(5));
        return t;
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
    if (sqlite3_exec(raw, kSchema, nullptr, nullptr, nullptr) != SQLITE_OK) fail(raw, "create table");
}

std::vector<Todo> SqliteTodoRepository::list() const {
    std::lock_guard lock(mu_);
    Statement st(db_.get(), std::string("SELECT ") + kColumns + " FROM todos ORDER BY id");
    std::vector<Todo> out;
    while (st.step()) out.push_back(st.todo());
    return out;
}

std::optional<Todo> SqliteTodoRepository::find(std::int64_t id) const {
    std::lock_guard lock(mu_);
    Statement st(db_.get(), std::string("SELECT ") + kColumns + " FROM todos WHERE id = ?");
    st.bind(1, id);
    if (!st.step()) return std::nullopt;
    return st.todo();
}

Todo SqliteTodoRepository::add(Todo todo) {
    std::lock_guard lock(mu_);
    // id is left out, so AUTOINCREMENT assigns one larger than any id ever used.
    Statement st(db_.get(),
                 "INSERT INTO todos (title, description, completed, created_at, updated_at) "
                 "VALUES (?, ?, ?, ?, ?)");
    st.bind(1, todo.title);
    st.bind(2, todo.description);
    st.bind(3, std::int64_t{todo.completed ? 1 : 0});
    st.bind(4, format_timestamp(todo.created_at));
    st.bind(5, format_timestamp(todo.updated_at));
    st.step();
    todo.id = sqlite3_last_insert_rowid(db_.get());
    return todo;
}

bool SqliteTodoRepository::update(const Todo& todo) {
    std::lock_guard lock(mu_);
    Statement st(db_.get(),
                 "UPDATE todos SET title = ?, description = ?, completed = ?, created_at = ?, "
                 "updated_at = ? WHERE id = ?");
    st.bind(1, todo.title);
    st.bind(2, todo.description);
    st.bind(3, std::int64_t{todo.completed ? 1 : 0});
    st.bind(4, format_timestamp(todo.created_at));
    st.bind(5, format_timestamp(todo.updated_at));
    st.bind(6, todo.id);
    st.step();
    return sqlite3_changes(db_.get()) > 0;
}

bool SqliteTodoRepository::remove(std::int64_t id) {
    std::lock_guard lock(mu_);
    Statement st(db_.get(), "DELETE FROM todos WHERE id = ?");
    st.bind(1, id);
    st.step();
    return sqlite3_changes(db_.get()) > 0;
}
