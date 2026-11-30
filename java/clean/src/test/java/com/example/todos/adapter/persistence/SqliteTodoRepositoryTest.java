package com.example.todos.adapter.persistence;

import com.example.todos.entity.Todo;
import com.example.todos.usecase.TodoRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertEquals;

class SqliteTodoRepositoryTest extends TodoRepositoryContract {

    @TempDir
    Path dir;

    private SqliteTodoRepository repository;

    @BeforeEach
    void setUp() {
        repository = new SqliteTodoRepository(dbPath());
    }

    @AfterEach
    void tearDown() throws Exception {
        repository.close();
    }

    @Override
    TodoRepository repository() {
        return repository;
    }

    private String dbPath() {
        return dir.resolve("todos.db").toString();
    }

    @Test
    void dataAndIdCounterSurviveReopen() throws Exception {
        long id = repository.nextId();
        Todo todo = Todo.create(id, "Buy milk", "2% please", CREATED);
        repository.save(todo);
        long deleted = repository.nextId();
        repository.save(Todo.create(deleted, "Gone", "", CREATED));
        repository.delete(deleted);
        repository.close();

        repository = new SqliteTodoRepository(dbPath());
        assertEquals(todo, repository.findById(id).orElseThrow());
        assertEquals(deleted + 1, repository.nextId());
    }
}
