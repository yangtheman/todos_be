#include "todo/infrastructure/in_memory_todo_repository.hpp"

namespace todo::infrastructure {

using domain::Todo;
using domain::TodoId;

TodoId InMemoryTodoRepository::next_id() {
    std::lock_guard lock(mu_);
    return TodoId(++last_id_);  // only grows, so deleted ids are never reused
}

std::optional<Todo> InMemoryTodoRepository::find_by_id(TodoId id) const {
    std::lock_guard lock(mu_);
    const auto it = todos_.find(id.value());
    if (it == todos_.end()) return std::nullopt;
    return it->second;
}

std::vector<Todo> InMemoryTodoRepository::find_all() const {
    std::lock_guard lock(mu_);
    std::vector<Todo> out;
    out.reserve(todos_.size());
    for (const auto& [id, todo] : todos_) out.push_back(todo);
    return out;
}

void InMemoryTodoRepository::save(const Todo& todo) {
    std::lock_guard lock(mu_);
    todos_.insert_or_assign(todo.id().value(), todo);
}

void InMemoryTodoRepository::remove(TodoId id) {
    std::lock_guard lock(mu_);
    todos_.erase(id.value());
}

}  // namespace todo::infrastructure
