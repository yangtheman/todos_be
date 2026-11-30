package com.example.todos.adapter.persistence;

import com.example.todos.entity.Todo;
import com.example.todos.usecase.TodoRepository;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Behavior every TodoRepository adapter must share. Subclasses supply the repository. */
abstract class TodoRepositoryContract {

    static final Instant CREATED = Instant.parse("2026-11-26T10:00:00Z");
    static final Instant LATER = Instant.parse("2026-11-26T11:30:00.123456Z");

    abstract TodoRepository repository();

    @Test
    void idsStartAtOneAndIncrease() {
        assertEquals(1, repository().nextId());
        assertEquals(2, repository().nextId());
    }

    @Test
    void savesAndLoadsEveryField() {
        TodoRepository repo = repository();
        Todo todo = new Todo(repo.nextId(), "Buy milk", "2% please é😀", true, CREATED, LATER);
        repo.save(todo);
        assertEquals(todo, repo.findById(todo.id()).orElseThrow());
    }

    @Test
    void saveReplacesExistingTodo() {
        TodoRepository repo = repository();
        long id = repo.nextId();
        repo.save(Todo.create(id, "Buy milk", "", CREATED));
        repo.save(new Todo(id, "Buy oat milk", "", true, CREATED, LATER));
        Todo loaded = repo.findById(id).orElseThrow();
        assertEquals("Buy oat milk", loaded.title());
        assertTrue(loaded.completed());
        assertEquals(1, repo.findAll().size());
    }

    @Test
    void findAllReturnsIdOrder() {
        TodoRepository repo = repository();
        long a = repo.nextId();
        long b = repo.nextId();
        long c = repo.nextId();
        repo.save(Todo.create(c, "c", "", CREATED));
        repo.save(Todo.create(a, "a", "", CREATED));
        repo.save(Todo.create(b, "b", "", CREATED));
        assertEquals(List.of(a, b, c), repo.findAll().stream().map(Todo::id).toList());
    }

    @Test
    void deleteReportsWhetherTodoExisted() {
        TodoRepository repo = repository();
        long id = repo.nextId();
        repo.save(Todo.create(id, "Buy milk", "", CREATED));
        assertTrue(repo.delete(id));
        assertTrue(repo.findById(id).isEmpty());
        assertTrue(repo.findAll().isEmpty());
        assertFalse(repo.delete(id));
    }

    @Test
    void deletedIdIsNotReused() {
        TodoRepository repo = repository();
        long id = repo.nextId();
        repo.save(Todo.create(id, "Buy milk", "", CREATED));
        repo.delete(id);
        assertTrue(repo.nextId() > id);
    }
}
