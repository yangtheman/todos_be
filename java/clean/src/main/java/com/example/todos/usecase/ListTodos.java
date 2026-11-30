package com.example.todos.usecase;

import com.example.todos.entity.Todo;

import java.util.Comparator;
import java.util.List;

public final class ListTodos {

    private final TodoRepository repository;

    public ListTodos(TodoRepository repository) {
        this.repository = repository;
    }

    public List<TodoOutput> execute() {
        return repository.findAll().stream()
                .sorted(Comparator.comparingLong(Todo::id))
                .map(TodoOutput::from)
                .toList();
    }
}
