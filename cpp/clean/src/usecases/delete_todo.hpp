#pragma once

#include <cstdint>

#include "usecases/errors.hpp"
#include "usecases/todo_repository.hpp"

class DeleteTodo {
public:
    explicit DeleteTodo(TodoRepository& repo) : repo_(repo) {}

    void execute(std::int64_t id) {
        if (!repo_.remove(id)) throw NotFoundError(id);
    }

private:
    TodoRepository& repo_;
};
