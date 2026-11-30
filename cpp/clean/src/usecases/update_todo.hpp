#pragma once

#include <chrono>

#include "entities/todo.hpp"
#include "usecases/dto.hpp"
#include "usecases/errors.hpp"
#include "usecases/todo_repository.hpp"

// Applies a partial update: only fields present in the input change.
class UpdateTodo {
public:
    explicit UpdateTodo(TodoRepository& repo) : repo_(repo) {}

    // Throws NotFoundError or ValidationError.
    TodoOutput execute(const UpdateTodoInput& in) {
        auto todo = repo_.find(in.id);
        if (!todo) throw NotFoundError(in.id);

        if (in.title) todo->title = validated_title(*in.title);
        if (in.description) todo->description = validated_description(*in.description);
        if (in.completed) todo->completed = *in.completed;
        todo->updated_at = std::chrono::system_clock::now();

        // The todo can be deleted by another request between find and update.
        if (!repo_.update(*todo)) throw NotFoundError(in.id);
        return to_output(*todo);
    }

private:
    TodoRepository& repo_;
};
