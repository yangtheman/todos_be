#pragma once

#include <string>
#include <variant>

#include "todo/domain/value_objects.hpp"

// Domain events: facts about something that already happened to a Todo,
// named in the past tense. The aggregate records them; the application
// service publishes them after the change is saved.

namespace todo::domain {

struct TodoCreated {
    TodoId id;
    std::string title;
};

struct TodoRenamed {
    TodoId id;
    std::string old_title;
    std::string new_title;
};

struct TodoCompleted {
    TodoId id;
};

struct TodoReopened {
    TodoId id;
};

struct TodoDeleted {
    TodoId id;
};

// std::variant is a type-safe union: a DomainEvent holds exactly one of these.
using DomainEvent = std::variant<TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted>;

}  // namespace todo::domain
