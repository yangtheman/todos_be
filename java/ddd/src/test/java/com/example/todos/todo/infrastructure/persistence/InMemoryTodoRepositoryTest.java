package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.TodoRepository;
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
