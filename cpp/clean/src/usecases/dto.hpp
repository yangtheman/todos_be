#pragma once

#include <cstdint>
#include <optional>
#include <string>

#include "entities/todo.hpp"

// Plain data crossing the use case boundary. Controllers build inputs;
// presenters read outputs. Neither side sees the entity directly.

struct CreateTodoInput {
    std::string title;
    std::string description;
};

// std::nullopt means "field absent from the PATCH body, leave unchanged".
struct UpdateTodoInput {
    std::int64_t id = 0;
    std::optional<std::string> title;
    std::optional<std::string> description;
    std::optional<bool> completed;
};

struct TodoOutput {
    std::int64_t id;
    std::string title;
    std::string description;
    bool completed;
    Timestamp created_at;
    Timestamp updated_at;
};

inline TodoOutput to_output(const Todo& t) {
    return {t.id, t.title, t.description, t.completed, t.created_at, t.updated_at};
}
