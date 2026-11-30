package com.example.todos.usecase;

import com.example.todos.entity.Todo;

import java.time.Clock;

/** Applies a partial patch: each non-null field in the input replaces the stored value. */
public final class UpdateTodo {

    private final TodoRepository repository;
    private final Clock clock;

    public UpdateTodo(TodoRepository repository, Clock clock) {
        this.repository = repository;
        this.clock = clock;
    }

    public TodoOutput execute(UpdateTodoInput input) {
        Todo current = repository.findById(input.id())
                .orElseThrow(() -> new TodoNotFoundException(input.id()));
        if (input.isEmpty()) {
            return TodoOutput.from(current);
        }

        // The Todo constructor re-validates title and description.
        Todo updated = new Todo(
                current.id(),
                input.title() != null ? input.title() : current.title(),
                input.description() != null ? input.description() : current.description(),
                input.completed() != null ? input.completed() : current.completed(),
                current.createdAt(),
                clock.instant());
        repository.save(updated);
        return TodoOutput.from(updated);
    }
}
