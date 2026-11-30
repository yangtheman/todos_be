package com.example.todos.usecase;

import com.example.todos.entity.Todo;
import com.example.todos.entity.ValidationException;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class UpdateTodoTest {

    private static final Instant CREATED = Instant.parse("2026-11-26T10:00:00Z");
    private static final Instant LATER = Instant.parse("2026-11-26T11:00:00Z");

    private FakeRepository repository;
    private UpdateTodo updateTodo;

    @BeforeEach
    void setUp() {
        repository = new FakeRepository();
        repository.save(Todo.create(1, "Buy milk", "2% please", CREATED));
        updateTodo = new UpdateTodo(repository, Clock.fixed(LATER, ZoneOffset.UTC));
    }

    @Test
    void completesTodoAndKeepsOtherFields() {
        TodoOutput out = updateTodo.execute(new UpdateTodoInput(1, null, null, true));

        assertTrue(out.completed());
        assertEquals("Buy milk", out.title());
        assertEquals("2% please", out.description());
        assertEquals(CREATED, out.createdAt());
        assertEquals(LATER, out.updatedAt());
        assertTrue(repository.findById(1).orElseThrow().completed());
    }

    @Test
    void renamesWithTrimmedTitle() {
        TodoOutput out = updateTodo.execute(new UpdateTodoInput(1, "  Buy oat milk ", null, null));

        assertEquals("Buy oat milk", out.title());
    }

    @Test
    void rejectsBlankTitleAndLeavesTodoUnchanged() {
        assertThrows(ValidationException.class,
                () -> updateTodo.execute(new UpdateTodoInput(1, "", null, null)));

        assertEquals("Buy milk", repository.findById(1).orElseThrow().title());
    }

    @Test
    void throwsNotFoundForUnknownId() {
        assertThrows(TodoNotFoundException.class,
                () -> updateTodo.execute(new UpdateTodoInput(999, null, null, true)));
    }

    private static final class FakeRepository implements TodoRepository {
        private final Map<Long, Todo> todos = new HashMap<>();
        private long lastId;

        @Override
        public long nextId() {
            return ++lastId;
        }

        @Override
        public Optional<Todo> findById(long id) {
            return Optional.ofNullable(todos.get(id));
        }

        @Override
        public List<Todo> findAll() {
            return new ArrayList<>(todos.values());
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
}
