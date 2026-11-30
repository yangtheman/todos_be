#pragma once

#include <cstdint>

#include "usecases/dto.hpp"
#include "usecases/errors.hpp"
#include "usecases/todo_repository.hpp"

class GetTodo {
public:
    explicit GetTodo(const TodoRepository& repo) : repo_(repo) {}

    TodoOutput execute(std::int64_t id) const {
        const auto todo = repo_.find(id);
        if (!todo) throw NotFoundError(id);
        return to_output(*todo);
    }

private:
    const TodoRepository& repo_;
};
