#include "todo/application/todo_application_service.hpp"

#include <string>
#include <utility>

#include "todo/domain/errors.hpp"

namespace todo::application {

using domain::Description;
using domain::Title;
using domain::Todo;
using domain::TodoId;

Todo TodoApplicationService::load(TodoId id) const {
    auto todo = repo_.find_by_id(id);
    if (!todo) throw domain::TodoNotFound("todo " + std::to_string(id.value()) + " not found");
    return std::move(*todo);
}

std::vector<Todo> TodoApplicationService::list_todos() const { return repo_.find_all(); }

Todo TodoApplicationService::get_todo(std::int64_t id) const { return load(TodoId(id)); }

Todo TodoApplicationService::create_todo(const CreateTodoCommand& cmd) {
    // Build value objects first: if either is invalid, no id is consumed.
    Title title(cmd.title);
    Description description(cmd.description);

    std::lock_guard lock(write_mu_);
    Todo todo = Todo::create(repo_.next_id(), std::move(title), std::move(description));
    // Pull before saving so the stored copy does not carry already-published events.
    const auto events = todo.pull_events();
    repo_.save(todo);
    publisher_.publish(events);
    return todo;
}

// Translates a partial update into domain verbs: {"completed": true} becomes
// complete(), {"completed": false} becomes reopen().
Todo TodoApplicationService::update_todo(const UpdateTodoCommand& cmd) {
    const TodoId id(cmd.id);
    // Validate every field before touching the aggregate, so a bad field
    // rejects the whole request.
    std::optional<Title> title;
    std::optional<Description> description;
    if (cmd.title) title.emplace(*cmd.title);
    if (cmd.description) description.emplace(*cmd.description);

    std::lock_guard lock(write_mu_);
    Todo todo = load(id);
    if (title) todo.rename(std::move(*title));
    if (description) todo.change_description(std::move(*description));
    if (cmd.completed) {
        if (*cmd.completed) todo.complete();
        else todo.reopen();
    }
    // Pull before saving so the stored copy does not carry already-published events.
    const auto events = todo.pull_events();
    repo_.save(todo);
    publisher_.publish(events);
    return todo;
}

void TodoApplicationService::delete_todo(std::int64_t id) {
    const TodoId todo_id(id);
    std::lock_guard lock(write_mu_);
    Todo todo = load(todo_id);
    todo.mark_deleted();
    const auto events = todo.pull_events();
    repo_.remove(todo_id);
    publisher_.publish(events);
}

}  // namespace todo::application
