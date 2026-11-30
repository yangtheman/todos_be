package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.TodoRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import redis.clients.jedis.JedisPooled;

import java.net.URI;
import java.util.UUID;

import static org.junit.jupiter.api.Assumptions.assumeTrue;

/**
 * Runs against REDIS_URL (default redis://localhost:6380) under a random prefix,
 * and deletes its keys afterwards. Skipped when Redis is not reachable.
 */
class RedisTodoRepositoryTest extends TodoRepositoryContract {

    private static final String URL =
            System.getenv().getOrDefault("REDIS_URL", "redis://localhost:6380");

    private String prefix;
    private RedisTodoRepository repository;

    @BeforeEach
    void setUp() {
        prefix = "todos:java:ddd:test:" + UUID.randomUUID() + ":";
        try {
            repository = new RedisTodoRepository(URL, prefix);
        } catch (StorageException e) {
            assumeTrue(false, "Redis not reachable at " + URL);
        }
    }

    @AfterEach
    void tearDown() {
        if (repository == null) {
            return;
        }
        repository.close();
        try (JedisPooled redis = new JedisPooled(URI.create(URL))) {
            redis.keys(prefix + "*").forEach(redis::del);
        }
    }

    @Override
    TodoRepository repository() {
        return repository;
    }
}
