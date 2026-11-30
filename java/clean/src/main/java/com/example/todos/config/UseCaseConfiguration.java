package com.example.todos.config;

import com.example.todos.adapter.persistence.InMemoryTodoRepository;
import com.example.todos.adapter.persistence.RedisTodoRepository;
import com.example.todos.adapter.persistence.SqliteTodoRepository;
import com.example.todos.usecase.CreateTodo;
import com.example.todos.usecase.DeleteTodo;
import com.example.todos.usecase.GetTodo;
import com.example.todos.usecase.ListTodos;
import com.example.todos.usecase.TodoRepository;
import com.example.todos.usecase.UpdateTodo;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;

import java.time.Clock;

/**
 * Composition root. The only class that names both the use cases and the concrete
 * repository; use cases stay free of Spring annotations.
 */
@Configuration
public class UseCaseConfiguration {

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
                    env.getProperty("REDIS_PREFIX", "todos:java:clean:"));
            default -> throw new UnknownStorageException(storage);
        };
    }

    @Bean
    ListTodos listTodos(TodoRepository repository) {
        return new ListTodos(repository);
    }

    @Bean
    GetTodo getTodo(TodoRepository repository) {
        return new GetTodo(repository);
    }

    @Bean
    CreateTodo createTodo(TodoRepository repository, Clock clock) {
        return new CreateTodo(repository, clock);
    }

    @Bean
    UpdateTodo updateTodo(TodoRepository repository, Clock clock) {
        return new UpdateTodo(repository, clock);
    }

    @Bean
    DeleteTodo deleteTodo(TodoRepository repository) {
        return new DeleteTodo(repository);
    }
}
