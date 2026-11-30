#pragma once

#include <cstdint>
#include <map>
#include <mutex>

#include "usecases/todo_repository.hpp"

// Adapter implementing the TodoRepository port with a std::map. The mutex
// makes it safe to share across the server's per-connection threads.
class InMemoryTodoRepository final : public TodoRepository {
public:
    std::vector<Todo> list() const override;
    std::optional<Todo> find(std::int64_t id) const override;
    Todo add(Todo todo) override;
    bool update(const Todo& todo) override;
    bool remove(std::int64_t id) override;

private:
    mutable std::mutex mu_;  // mutable so const readers can lock it
    std::map<std::int64_t, Todo> todos_;  // ordered by id
    std::int64_t next_id_ = 1;
};
