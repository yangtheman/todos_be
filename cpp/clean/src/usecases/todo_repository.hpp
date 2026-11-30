#pragma once

#include <cstdint>
#include <optional>
#include <vector>

#include "entities/todo.hpp"

// Port owned by the use case layer. Adapters implement it; use cases depend
// only on this abstract class, never on a concrete store.
class TodoRepository {
public:
    virtual ~TodoRepository() = default;

    // All todos sorted by id.
    virtual std::vector<Todo> list() const = 0;
    virtual std::optional<Todo> find(std::int64_t id) const = 0;
    // Stores a new todo, assigns the next id, and returns the stored copy.
    virtual Todo add(Todo todo) = 0;
    // Replaces an existing todo. Returns false if the id is unknown.
    virtual bool update(const Todo& todo) = 0;
    // Returns false if the id is unknown.
    virtual bool remove(std::int64_t id) = 0;
};
