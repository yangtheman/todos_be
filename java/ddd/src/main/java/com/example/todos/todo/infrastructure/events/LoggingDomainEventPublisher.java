package com.example.todos.todo.infrastructure.events;

import com.example.todos.todo.application.DomainEventPublisher;
import com.example.todos.todo.domain.TodoEvent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.util.List;

/** Publishes events by logging them. A message broker adapter would replace this. */
public class LoggingDomainEventPublisher implements DomainEventPublisher {

    private static final Logger log = LoggerFactory.getLogger(LoggingDomainEventPublisher.class);

    @Override
    public void publish(List<TodoEvent> events) {
        for (TodoEvent event : events) {
            log.info("domain event: {}", event);
        }
    }
}
