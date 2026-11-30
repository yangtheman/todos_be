package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoRepository;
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
        TodoId id = repository.nextId();
        Todo kept = todo(id, "Buy milk");
        repository.save(kept);
        TodoId deleted = repository.nextId();
        repository.save(todo(deleted, "Gone"));
        repository.delete(deleted);
        repository.close();

        repository = new SqliteTodoRepository(dbPath());
        assertSameState(kept, repository.findById(id).orElseThrow());
        assertEquals(new TodoId(deleted.value() + 1), repository.nextId());
    }
}
