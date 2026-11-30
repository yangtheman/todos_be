package com.example.todos.usecase;

import com.example.todos.entity.Todo;

import java.util.List;
import java.util.Optional;

/** Storage port owned by the use case layer. Adapters implement it. */
public interface TodoRepository {

    /** Reserves the next id. Ids start at 1 and are never reused. */
    long nextId();

    Optional<Todo> findById(long id);

    List<Todo> findAll();

    void save(Todo todo);

    /** Returns false if no todo had that id. */
    boolean delete(long id);
}
