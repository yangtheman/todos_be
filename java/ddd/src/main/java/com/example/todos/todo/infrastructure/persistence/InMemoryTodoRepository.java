package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.Description;
import com.example.todos.todo.domain.Title;
import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoRepository;

import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Stores immutable snapshots, not live aggregates, so a caller mutating a loaded
 * Todo changes nothing until it calls save().
 */
public class InMemoryTodoRepository implements TodoRepository {

    private record Snapshot(
            long id, String title, String description, boolean completed, Instant createdAt, Instant updatedAt) {

        static Snapshot of(Todo todo) {
            return new Snapshot(
                    todo.id().value(),
                    todo.title().value(),
                    todo.description().value(),
                    todo.isCompleted(),
                    todo.createdAt(),
                    todo.updatedAt());
        }

        Todo toAggregate() {
            return Todo.reconstitute(
                    new TodoId(id),
                    new Title(title),
                    new Description(description),
                    completed,
                    createdAt,
                    updatedAt);
        }
    }

    private final AtomicLong lastId = new AtomicLong();
    private final ConcurrentHashMap<Long, Snapshot> snapshots = new ConcurrentHashMap<>();

    @Override
    public TodoId nextId() {
        return new TodoId(lastId.incrementAndGet());
    }

    @Override
    public Optional<Todo> findById(TodoId id) {
        return Optional.ofNullable(snapshots.get(id.value())).map(Snapshot::toAggregate);
    }

    @Override
    public List<Todo> findAll() {
        return snapshots.values().stream()
                .sorted(Comparator.comparingLong(Snapshot::id))
                .map(Snapshot::toAggregate)
                .toList();
    }

    @Override
    public void save(Todo todo) {
        snapshots.put(todo.id().value(), Snapshot.of(todo));
    }

    @Override
    public void delete(TodoId id) {
        snapshots.remove(id.value());
    }
}
