package com.example.todos.usecase;

public final class GetTodo {

    private final TodoRepository repository;

    public GetTodo(TodoRepository repository) {
        this.repository = repository;
    }

    public TodoOutput execute(long id) {
        return repository.findById(id)
                .map(TodoOutput::from)
                .orElseThrow(() -> new TodoNotFoundException(id));
    }
}
