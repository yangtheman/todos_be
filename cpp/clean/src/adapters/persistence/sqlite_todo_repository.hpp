#pragma once

#include <memory>
#include <mutex>
#include <string>

#include "usecases/todo_repository.hpp"

struct sqlite3;  // from <sqlite3.h>; declared here so callers need not include it

// Adapter implementing the TodoRepository port with one SQLite connection.
// Table layout follows API.md; rows are mapped to Todo in the .cpp file.
class SqliteTodoRepository final : public TodoRepository {
public:
    // Opens or creates the database file and the todos table. ":memory:" gives
    // a private in-memory database. Throws StorageError.
    explicit SqliteTodoRepository(const std::string& path);

    std::vector<Todo> list() const override;
    std::optional<Todo> find(std::int64_t id) const override;
    Todo add(Todo todo) override;
    bool update(const Todo& todo) override;
    bool remove(std::int64_t id) override;

private:
    struct Close {
        void operator()(sqlite3* db) const;
    };

    // last_insert_rowid and changes are per connection, so each statement and
    // the read of its result must not interleave with another thread's.
    mutable std::mutex mu_;
    std::unique_ptr<sqlite3, Close> db_;
};
