package com.example.todos.todo.domain;

import java.time.Instant;

/**
 * Domain events recorded by the Todo aggregate. The interface is sealed, so this
 * file lists every event the bounded context can emit.
 */
public sealed interface TodoEvent {

    TodoId todoId();

    Instant occurredAt();

    record TodoCreated(TodoId todoId, Title title, Instant occurredAt) implements TodoEvent {
    }

    record TodoRenamed(TodoId todoId, Title title, Instant occurredAt) implements TodoEvent {
    }

    record TodoCompleted(TodoId todoId, Instant occurredAt) implements TodoEvent {
    }

    record TodoReopened(TodoId todoId, Instant occurredAt) implements TodoEvent {
    }

    record TodoDeleted(TodoId todoId, Instant occurredAt) implements TodoEvent {
    }
}
