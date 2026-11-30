#include "adapters/in_memory_todo_repository.hpp"

#include <utility>

std::vector<Todo> InMemoryTodoRepository::list() const {
    std::lock_guard lock(mu_);
    std::vector<Todo> out;
    out.reserve(todos_.size());
    for (const auto& [id, todo] : todos_) out.push_back(todo);
    return out;
}

std::optional<Todo> InMemoryTodoRepository::find(std::int64_t id) const {
    std::lock_guard lock(mu_);
    const auto it = todos_.find(id);
    if (it == todos_.end()) return std::nullopt;
    return it->second;
}

Todo InMemoryTodoRepository::add(Todo todo) {
    std::lock_guard lock(mu_);
    todo.id = next_id_++;  // ids only grow, so deleted ids are never reused
    todos_.emplace(todo.id, todo);
    return todo;
}

bool InMemoryTodoRepository::update(const Todo& todo) {
    std::lock_guard lock(mu_);
    const auto it = todos_.find(todo.id);
    if (it == todos_.end()) return false;
    it->second = todo;
    return true;
}

bool InMemoryTodoRepository::remove(std::int64_t id) {
    std::lock_guard lock(mu_);
    return todos_.erase(id) > 0;
}
