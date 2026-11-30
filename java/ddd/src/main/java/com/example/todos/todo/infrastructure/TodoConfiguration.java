package com.example.todos.todo.infrastructure;

import com.example.todos.todo.application.DomainEventPublisher;
import com.example.todos.todo.application.TodoApplicationService;
import com.example.todos.todo.domain.TodoRepository;
import com.example.todos.todo.infrastructure.events.LoggingDomainEventPublisher;
import com.example.todos.todo.infrastructure.persistence.InMemoryTodoRepository;
import com.example.todos.todo.infrastructure.persistence.RedisTodoRepository;
import com.example.todos.todo.infrastructure.persistence.SqliteTodoRepository;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;

import java.time.Clock;

/** Wires the todo context. Domain and application classes carry no Spring annotations. */
@Configuration
public class TodoConfiguration {

    @Bean
    Clock clock() {
        return Clock.systemUTC();
    }

    /**
     * Picks the storage adapter from the STORAGE environment variable. Spring's
     * Environment includes OS environment variables, so getProperty("STORAGE")
     * reads it directly. SQLite and Redis repositories implement AutoCloseable,
     * and Spring calls close() on them at shutdown.
     */
    @Bean
    TodoRepository todoRepository(Environment env) {
        String storage = env.getProperty("STORAGE", "memory");
        return switch (storage) {
            case "memory" -> new InMemoryTodoRepository();
            case "sqlite" -> new SqliteTodoRepository(env.getProperty("SQLITE_PATH", "todos.db"));
            case "redis" -> new RedisTodoRepository(
                    env.getProperty("REDIS_URL", "redis://localhost:6380"),
                    env.getProperty("REDIS_PREFIX", "todos:java:ddd:"));
            default -> throw new UnknownStorageException(storage);
        };
    }

    @Bean
    DomainEventPublisher domainEventPublisher() {
        return new LoggingDomainEventPublisher();
    }

    @Bean
    TodoApplicationService todoApplicationService(
            TodoRepository repository, DomainEventPublisher publisher, Clock clock) {
        return new TodoApplicationService(repository, publisher, clock);
    }
}
