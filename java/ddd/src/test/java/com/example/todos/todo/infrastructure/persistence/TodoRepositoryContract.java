package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.Description;
import com.example.todos.todo.domain.Title;
import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoRepository;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Behavior every TodoRepository implementation must share. Subclasses supply the repository. */
abstract class TodoRepositoryContract {

    static final Instant CREATED = Instant.parse("2026-11-26T10:00:00Z");
    static final Instant LATER = Instant.parse("2026-11-26T11:30:00.123456Z");

    abstract TodoRepository repository();

    static Todo todo(TodoId id, String title) {
        return Todo.reconstitute(id, new Title(title), Description.EMPTY, false, CREATED, CREATED);
    }

    static void assertSameState(Todo expected, Todo actual) {
        assertEquals(expected.id(), actual.id());
        assertEquals(expected.title(), actual.title());
        assertEquals(expected.description(), actual.description());
        assertEquals(expected.isCompleted(), actual.isCompleted());
        assertEquals(expected.createdAt(), actual.createdAt());
        assertEquals(expected.updatedAt(), actual.updatedAt());
    }

    @Test
    void idsStartAtOneAndIncrease() {
        assertEquals(new TodoId(1), repository().nextId());
        assertEquals(new TodoId(2), repository().nextId());
    }

    @Test
    void savesAndLoadsEveryField() {
        TodoRepository repo = repository();
        Todo todo = Todo.reconstitute(repo.nextId(), new Title("Buy milk"),
                new Description("2% please é😀"), true, CREATED, LATER);
        repo.save(todo);
        Todo loaded = repo.findById(todo.id()).orElseThrow();
        assertSameState(todo, loaded);
        assertTrue(loaded.pullEvents().isEmpty(), "loading must not record events");
    }

    @Test
    void changesTakeEffectOnlyOnSave() {
        TodoRepository repo = repository();
        TodoId id = repo.nextId();
        repo.save(todo(id, "Buy milk"));
        Todo loaded = repo.findById(id).orElseThrow();
        loaded.complete(LATER);
        assertFalse(repo.findById(id).orElseThrow().isCompleted());
        repo.save(loaded);
        Todo reloaded = repo.findById(id).orElseThrow();
        assertTrue(reloaded.isCompleted());
        assertEquals(LATER, reloaded.updatedAt());
        assertEquals(1, repo.findAll().size());
    }

    @Test
    void findAllReturnsIdOrder() {
        TodoRepository repo = repository();
        TodoId a = repo.nextId();
        TodoId b = repo.nextId();
        TodoId c = repo.nextId();
        repo.save(todo(c, "c"));
        repo.save(todo(a, "a"));
        repo.save(todo(b, "b"));
        assertEquals(List.of(a, b, c), repo.findAll().stream().map(Todo::id).toList());
    }

    @Test
    void deleteRemovesTodo() {
        TodoRepository repo = repository();
        TodoId id = repo.nextId();
        repo.save(todo(id, "Buy milk"));
        repo.delete(id);
        assertTrue(repo.findById(id).isEmpty());
        assertTrue(repo.findAll().isEmpty());
    }

    @Test
    void deletedIdIsNotReused() {
        TodoRepository repo = repository();
        TodoId id = repo.nextId();
        repo.save(todo(id, "Buy milk"));
        repo.delete(id);
        assertTrue(repo.nextId().value() > id.value());
    }
}
