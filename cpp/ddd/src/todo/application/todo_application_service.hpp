#pragma once

#include <cstdint>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "todo/application/event_publisher.hpp"
#include "todo/domain/todo.hpp"
#include "todo/domain/todo_repository.hpp"

namespace todo::application {

// Commands carry raw input from the interface layer. The service turns the
// strings into value objects, so validation happens in the domain.

struct CreateTodoCommand {
    std::string title;
    std::string description;
};

// std::nullopt means "field absent from the request, leave unchanged".
struct UpdateTodoCommand {
    std::int64_t id = 0;
    std::optional<std::string> title;
    std::optional<std::string> description;
    std::optional<bool> completed;
};

// Each method is one use of the aggregate: load, call domain behavior, save,
// then publish the events the aggregate recorded.
class TodoApplicationService {
public:
    TodoApplicationService(domain::TodoRepository& repo, EventPublisher& publisher)
        : repo_(repo), publisher_(publisher) {}

    std::vector<domain::Todo> list_todos() const;
    // Throws TodoNotFound or DomainError (id <= 0).
    domain::Todo get_todo(std::int64_t id) const;
    // Throws DomainError.
    domain::Todo create_todo(const CreateTodoCommand& cmd);
    // Throws TodoNotFound or DomainError.
    domain::Todo update_todo(const UpdateTodoCommand& cmd);
    // Throws TodoNotFound or DomainError (id <= 0).
    void delete_todo(std::int64_t id);

private:
    domain::Todo load(domain::TodoId id) const;

    domain::TodoRepository& repo_;
    EventPublisher& publisher_;
    // Serializes load-modify-save so a concurrent delete cannot be undone by
    // an update saving a stale copy. A database would use a transaction.
    std::mutex write_mu_;
};

}  // namespace todo::application
