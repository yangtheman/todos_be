#include "todo/domain/todo.hpp"

#include <utility>

namespace todo::domain {

Todo::Todo(TodoId id, Title title, Description description, Timestamp now)
    : id_(id),
      title_(std::move(title)),
      description_(std::move(description)),
      created_at_(now),
      updated_at_(now) {}

Todo Todo::create(TodoId id, Title title, Description description) {
    Todo todo(id, std::move(title), std::move(description), std::chrono::system_clock::now());
    todo.events_.push_back(TodoCreated{id, todo.title_.value()});
    return todo;
}

Todo Todo::reconstitute(TodoId id, Title title, Description description, bool completed,
                        Timestamp created_at, Timestamp updated_at) {
    Todo todo(id, std::move(title), std::move(description), created_at);
    todo.completed_ = completed;
    todo.updated_at_ = updated_at;
    return todo;
}

// The verbs below are idempotent: repeating one that has no effect (renaming
// to the same title, completing a completed todo) records no event and
// leaves updated_at alone.

void Todo::rename(Title title) {
    if (title == title_) return;
    events_.push_back(TodoRenamed{id_, title_.value(), title.value()});
    title_ = std::move(title);
    touch();
}

void Todo::change_description(Description description) {
    if (description == description_) return;
    description_ = std::move(description);
    touch();
}

void Todo::complete() {
    if (completed_) return;
    completed_ = true;
    events_.push_back(TodoCompleted{id_});
    touch();
}

void Todo::reopen() {
    if (!completed_) return;
    completed_ = false;
    events_.push_back(TodoReopened{id_});
    touch();
}

void Todo::mark_deleted() { events_.push_back(TodoDeleted{id_}); }

std::vector<DomainEvent> Todo::pull_events() { return std::exchange(events_, {}); }

void Todo::touch() { updated_at_ = std::chrono::system_clock::now(); }

}  // namespace todo::domain
