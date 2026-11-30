package com.example.todos.todo.application;

import com.example.todos.todo.domain.TodoEvent;

import java.util.List;

/** Port for publishing domain events after a successful save. */
public interface DomainEventPublisher {

    void publish(List<TodoEvent> events);
}
