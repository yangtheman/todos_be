#pragma once

#include <chrono>
#include <utility>

#include "entities/todo.hpp"
#include "usecases/dto.hpp"
#include "usecases/todo_repository.hpp"

class CreateTodo {
public:
    explicit CreateTodo(TodoRepository& repo) : repo_(repo) {}

    // Throws ValidationError if the title or description breaks an entity rule.
    TodoOutput execute(const CreateTodoInput& in) {
        const auto now = std::chrono::system_clock::now();
        Todo todo;
        todo.title = validated_title(in.title);
        todo.description = validated_description(in.description);
        todo.created_at = now;
        todo.updated_at = now;
        return to_output(repo_.add(std::move(todo)));
    }

private:
    TodoRepository& repo_;
};
