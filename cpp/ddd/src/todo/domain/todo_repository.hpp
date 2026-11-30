#pragma once

#include <optional>
#include <vector>

#include "todo/domain/todo.hpp"

namespace todo::domain {

// Repository interface, owned by the domain. It loads and stores whole
// aggregates; infrastructure provides the implementation.
class TodoRepository {
public:
    virtual ~TodoRepository() = default;

    // Reserves a new id. Ids are never reused.
    virtual TodoId next_id() = 0;
    virtual std::optional<Todo> find_by_id(TodoId id) const = 0;
    // All todos sorted by id.
    virtual std::vector<Todo> find_all() const = 0;
    // Inserts or replaces the aggregate with the same id.
    virtual void save(const Todo& todo) = 0;
    virtual void remove(TodoId id) = 0;
};

}  // namespace todo::domain
