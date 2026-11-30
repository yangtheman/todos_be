package com.example.todos.todo.domain;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/**
 * Aggregate root. State changes only through the behavior methods below, each of
 * which records a domain event. There are no setters.
 */
public final class Todo {

    private final TodoId id;
    private Title title;
    private Description description;
    private boolean completed;
    private final Instant createdAt;
    private Instant updatedAt;
    private final List<TodoEvent> pendingEvents = new ArrayList<>();

    private Todo(
            TodoId id,
            Title title,
            Description description,
            boolean completed,
            Instant createdAt,
            Instant updatedAt) {
        this.id = Objects.requireNonNull(id);
        this.title = Objects.requireNonNull(title);
        this.description = Objects.requireNonNull(description);
        this.completed = completed;
        this.createdAt = Objects.requireNonNull(createdAt);
        this.updatedAt = Objects.requireNonNull(updatedAt);
    }

    public static Todo create(TodoId id, Title title, Description description, Instant now) {
        Todo todo = new Todo(id, title, description, false, now, now);
        todo.pendingEvents.add(new TodoEvent.TodoCreated(id, title, now));
        return todo;
    }

    /** Rebuilds a stored aggregate. For repositories only; records no events. */
    public static Todo reconstitute(
            TodoId id,
            Title title,
            Description description,
            boolean completed,
            Instant createdAt,
            Instant updatedAt) {
        return new Todo(id, title, description, completed, createdAt, updatedAt);
    }

    public void rename(Title newTitle, Instant now) {
        if (title.equals(newTitle)) {
            return;
        }
        title = newTitle;
        updatedAt = now;
        pendingEvents.add(new TodoEvent.TodoRenamed(id, newTitle, now));
    }

    public void changeDescription(Description newDescription, Instant now) {
        if (description.equals(newDescription)) {
            return;
        }
        description = newDescription;
        updatedAt = now;
    }

    public void complete(Instant now) {
        if (completed) {
            return;
        }
        completed = true;
        updatedAt = now;
        pendingEvents.add(new TodoEvent.TodoCompleted(id, now));
    }

    public void reopen(Instant now) {
        if (!completed) {
            return;
        }
        completed = false;
        updatedAt = now;
        pendingEvents.add(new TodoEvent.TodoReopened(id, now));
    }

    /** Records the deletion. The application service removes it from the repository. */
    public void delete(Instant now) {
        pendingEvents.add(new TodoEvent.TodoDeleted(id, now));
    }

    /** Returns events recorded since the last call and clears them. */
    public List<TodoEvent> pullEvents() {
        List<TodoEvent> events = List.copyOf(pendingEvents);
        pendingEvents.clear();
        return events;
    }

    public TodoId id() {
        return id;
    }

    public Title title() {
        return title;
    }

    public Description description() {
        return description;
    }

    public boolean isCompleted() {
        return completed;
    }

    public Instant createdAt() {
        return createdAt;
    }

    public Instant updatedAt() {
        return updatedAt;
    }
}
