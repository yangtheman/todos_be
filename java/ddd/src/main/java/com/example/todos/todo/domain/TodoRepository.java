package com.example.todos.todo.domain;

import java.util.List;
import java.util.Optional;

/** Loads and stores whole Todo aggregates. */
public interface TodoRepository {

    /** Reserves the next id. Ids start at 1 and are never reused. */
    TodoId nextId();

    Optional<Todo> findById(TodoId id);

    /** All todos, sorted by id. */
    List<Todo> findAll();

    void save(Todo todo);

    void delete(TodoId id);
}
