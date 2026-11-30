package com.example.todos.usecase;

public final class DeleteTodo {

    private final TodoRepository repository;

    public DeleteTodo(TodoRepository repository) {
        this.repository = repository;
    }

    public void execute(long id) {
        if (!repository.delete(id)) {
            throw new TodoNotFoundException(id);
        }
    }
}
