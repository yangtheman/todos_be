package com.example.todos.todo.domain;

import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class TodoTest {

    private static final TodoId ID = new TodoId(1);
    private static final Instant T0 = Instant.parse("2026-11-26T10:00:00Z");
    private static final Instant T1 = Instant.parse("2026-11-26T11:00:00Z");

    private static Todo newTodo() {
        Todo todo = Todo.create(ID, new Title("Buy milk"), Description.EMPTY, T0);
        todo.pullEvents();
        return todo;
    }

    @Test
    void createRecordsTodoCreated() {
        Todo todo = Todo.create(ID, new Title("Buy milk"), Description.EMPTY, T0);

        assertFalse(todo.isCompleted());
        assertEquals(List.of(new TodoEvent.TodoCreated(ID, new Title("Buy milk"), T0)), todo.pullEvents());
        assertTrue(todo.pullEvents().isEmpty());
    }

    @Test
    void completeMarksDoneAndRecordsEvent() {
        Todo todo = newTodo();

        todo.complete(T1);

        assertTrue(todo.isCompleted());
        assertEquals(T1, todo.updatedAt());
        assertEquals(List.of(new TodoEvent.TodoCompleted(ID, T1)), todo.pullEvents());
    }

    @Test
    void completingTwiceRecordsOneEvent() {
        Todo todo = newTodo();

        todo.complete(T1);
        todo.complete(T1);

        assertEquals(1, todo.pullEvents().size());
    }

    @Test
    void reopenUndoesComplete() {
        Todo todo = newTodo();
        todo.complete(T1);
        todo.pullEvents();

        todo.reopen(T1);

        assertFalse(todo.isCompleted());
        assertEquals(List.of(new TodoEvent.TodoReopened(ID, T1)), todo.pullEvents());
    }

    @Test
    void renameRecordsEventOnlyWhenTitleChanges() {
        Todo todo = newTodo();

        todo.rename(new Title("Buy milk"), T1);
        assertTrue(todo.pullEvents().isEmpty());
        assertEquals(T0, todo.updatedAt());

        todo.rename(new Title("Buy oat milk"), T1);
        assertEquals("Buy oat milk", todo.title().value());
        assertEquals(List.of(new TodoEvent.TodoRenamed(ID, new Title("Buy oat milk"), T1)), todo.pullEvents());
    }
}
