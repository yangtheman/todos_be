package com.example.todos.adapter.persistence;

import com.example.todos.entity.Todo;
import com.example.todos.usecase.TodoRepository;

import java.util.List;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/** Thread-safe in-memory store. Todo is immutable, so stored instances can be shared. */
public final class InMemoryTodoRepository implements TodoRepository {

    private final AtomicLong lastId = new AtomicLong();
    private final ConcurrentHashMap<Long, Todo> todos = new ConcurrentHashMap<>();

    @Override
    public long nextId() {
        return lastId.incrementAndGet();
    }

    @Override
    public Optional<Todo> findById(long id) {
        return Optional.ofNullable(todos.get(id));
    }

    @Override
    public List<Todo> findAll() {
        return List.copyOf(todos.values());
    }

    @Override
    public void save(Todo todo) {
        todos.put(todo.id(), todo);
    }

    @Override
    public boolean delete(long id) {
        return todos.remove(id) != null;
    }
}
