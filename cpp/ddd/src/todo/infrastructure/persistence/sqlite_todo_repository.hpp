#pragma once

#include <memory>
#include <mutex>
#include <string>

#include "todo/domain/todo_repository.hpp"

struct sqlite3;  // from <sqlite3.h>; declared here so callers need not include it

namespace todo::infrastructure {

// Implements the domain's repository interface with one SQLite connection.
// The todos table follows API.md. A second table, todo_ids, backs next_id().
class SqliteTodoRepository final : public domain::TodoRepository {
public:
    // Opens or creates the database file and both tables. ":memory:" gives a
    // private in-memory database. Throws StorageError.
    explicit SqliteTodoRepository(const std::string& path);

    domain::TodoId next_id() override;
    std::optional<domain::Todo> find_by_id(domain::TodoId id) const override;
    std::vector<domain::Todo> find_all() const override;
    void save(const domain::Todo& todo) override;
    void remove(domain::TodoId id) override;

private:
    struct Close {
        void operator()(sqlite3* db) const;
    };

    // last_insert_rowid is per connection, so an INSERT and the read of its
    // id must not interleave with another thread's statements.
    mutable std::mutex mu_;
    std::unique_ptr<sqlite3, Close> db_;
};

}  // namespace todo::infrastructure
