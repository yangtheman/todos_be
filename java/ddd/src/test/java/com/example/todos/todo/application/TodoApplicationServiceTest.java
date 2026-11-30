package com.example.todos.todo.application;

import com.example.todos.todo.domain.DomainValidationException;
import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoEvent;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoNotFoundException;
import com.example.todos.todo.domain.TodoRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class TodoApplicationServiceTest {

    private static final Instant NOW = Instant.parse("2026-11-26T10:00:00Z");

    private FakeRepository repository;
    private List<TodoEvent> published;
    private TodoApplicationService service;

    @BeforeEach
    void setUp() {
        repository = new FakeRepository();
        published = new ArrayList<>();
        service = new TodoApplicationService(repository, published::addAll, Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @Test
    void completingATodoSavesAndPublishesTodoCompleted() {
        service.createTodo(new CreateTodoCommand("Buy milk", null));
        published.clear();

        Todo todo = service.updateTodo(new UpdateTodoCommand(1, null, null, true));

        assertTrue(todo.isCompleted());
        assertTrue(repository.findById(new TodoId(1)).orElseThrow().isCompleted());
        assertEquals(1, published.size());
        assertInstanceOf(TodoEvent.TodoCompleted.class, published.get(0));
    }

    @Test
    void invalidTitleDoesNotConsumeAnId() {
        assertThrows(DomainValidationException.class,
                () -> service.createTodo(new CreateTodoCommand("   ", null)));

        Todo todo = service.createTodo(new CreateTodoCommand("Walk dog", null));

        assertEquals(1, todo.id().value());
    }

    @Test
    void updatingUnknownTodoThrowsNotFound() {
        assertThrows(TodoNotFoundException.class,
                () -> service.updateTodo(new UpdateTodoCommand(999, null, null, true)));
    }

    @Test
    void deletePublishesTodoDeleted() {
        service.createTodo(new CreateTodoCommand("Buy milk", null));
        published.clear();

        service.deleteTodo(1);

        assertTrue(repository.findById(new TodoId(1)).isEmpty());
        assertInstanceOf(TodoEvent.TodoDeleted.class, published.get(0));
    }

    private static final class FakeRepository implements TodoRepository {
        private final Map<Long, Todo> todos = new HashMap<>();
        private long lastId;

        @Override
        public TodoId nextId() {
            return new TodoId(++lastId);
        }

        @Override
        public Optional<Todo> findById(TodoId id) {
            return Optional.ofNullable(todos.get(id.value()));
        }

        @Override
        public List<Todo> findAll() {
            return todos.values().stream().sorted(Comparator.comparingLong(t -> t.id().value())).toList();
        }

        @Override
        public void save(Todo todo) {
            todos.put(todo.id().value(), todo);
        }

        @Override
        public void delete(TodoId id) {
            todos.remove(id.value());
        }
    }
}
