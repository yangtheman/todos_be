package com.example.todos.usecase;

import com.example.todos.entity.Todo;

import java.time.Clock;

public final class CreateTodo {

    private final TodoRepository repository;
    private final Clock clock;

    public CreateTodo(TodoRepository repository, Clock clock) {
        this.repository = repository;
        this.clock = clock;
    }

    public TodoOutput execute(CreateTodoInput input) {
        // Validate before reserving an id so rejected requests don't consume ids.
        String title = Todo.validTitle(input.title());
        String description = Todo.validDescription(input.description());

        Todo todo = Todo.create(repository.nextId(), title, description, clock.instant());
        repository.save(todo);
        return TodoOutput.from(todo);
    }
}
