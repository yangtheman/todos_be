package com.example.todos.adapter.persistence;

import com.example.todos.usecase.TodoRepository;
import org.junit.jupiter.api.BeforeEach;

class InMemoryTodoRepositoryTest extends TodoRepositoryContract {

    private TodoRepository repository;

    @BeforeEach
    void setUp() {
        repository = new InMemoryTodoRepository();
    }

    @Override
    TodoRepository repository() {
        return repository;
    }
}
