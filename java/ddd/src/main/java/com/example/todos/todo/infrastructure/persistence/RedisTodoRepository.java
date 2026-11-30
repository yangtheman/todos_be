package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.Description;
import com.example.todos.todo.domain.Title;
import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoRepository;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import redis.clients.jedis.AbstractTransaction;
import redis.clients.jedis.JedisPooled;
import redis.clients.jedis.exceptions.JedisException;

import java.net.URI;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * Stores Todo aggregates in Redis. Keys, under a configurable prefix:
 *   next_id     string      INCR allocates an id; never decremented, so ids aren't reused
 *   todo:{id}   string      the aggregate as JSON, same shape as the API resource
 *   ids         sorted set  member and score = id, so ZRANGE returns id order
 * JedisPooled holds a connection pool and is safe to share across request threads.
 */
public final class RedisTodoRepository implements TodoRepository, AutoCloseable {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final JedisPooled redis;
    private final String prefix;

    public RedisTodoRepository(String url, String prefix) {
        this.redis = new JedisPooled(URI.create(url));
        this.prefix = prefix;
        try {
            redis.ping(); // fail at startup, not on the first request
        } catch (JedisException e) {
            redis.close();
            throw new StorageException("cannot reach Redis at " + url, e);
        }
    }

    @Override
    public TodoId nextId() {
        return new TodoId(call(() -> redis.incr(prefix + "next_id")));
    }

    @Override
    public Optional<Todo> findById(TodoId id) {
        String json = call(() -> redis.get(todoKey(id.value())));
        return Optional.ofNullable(json).map(RedisTodoRepository::fromJson);
    }

    @Override
    public List<Todo> findAll() {
        return call(() -> {
            List<String> ids = redis.zrange(prefix + "ids", 0, -1);
            if (ids.isEmpty()) {
                return List.of();
            }
            String[] keys = ids.stream().map(id -> prefix + "todo:" + id).toArray(String[]::new);
            List<Todo> todos = new ArrayList<>(keys.length);
            for (String json : redis.mget(keys)) {
                if (json != null) { // deleted between ZRANGE and MGET
                    todos.add(fromJson(json));
                }
            }
            return todos;
        });
    }

    @Override
    public void save(Todo todo) {
        long id = todo.id().value();
        String json = toJson(todo);
        call(() -> {
            // MULTI/EXEC so the JSON and the index entry are written together.
            try (AbstractTransaction tx = redis.multi()) {
                tx.set(todoKey(id), json);
                tx.zadd(prefix + "ids", id, Long.toString(id));
                return tx.exec();
            }
        });
    }

    @Override
    public void delete(TodoId id) {
        call(() -> {
            try (AbstractTransaction tx = redis.multi()) {
                tx.del(todoKey(id.value()));
                tx.zrem(prefix + "ids", Long.toString(id.value()));
                return tx.exec();
            }
        });
    }

    @Override
    public void close() {
        redis.close();
    }

    private String todoKey(long id) {
        return prefix + "todo:" + id;
    }

    private interface RedisCall<T> {
        T run();
    }

    private static <T> T call(RedisCall<T> body) {
        try {
            return body.run();
        } catch (JedisException e) {
            throw new StorageException("Redis command failed", e);
        }
    }

    // Aggregate <-> JSON with the API's snake_case keys and RFC 3339 timestamps.
    static String toJson(Todo todo) {
        return JSON.createObjectNode()
                .put("id", todo.id().value())
                .put("title", todo.title().value())
                .put("description", todo.description().value())
                .put("completed", todo.isCompleted())
                .put("created_at", todo.createdAt().toString())
                .put("updated_at", todo.updatedAt().toString())
                .toString();
    }

    static Todo fromJson(String json) {
        try {
            JsonNode node = JSON.readTree(json);
            return Todo.reconstitute(
                    new TodoId(node.get("id").asLong()),
                    new Title(node.get("title").asText()),
                    new Description(node.get("description").asText()),
                    node.get("completed").asBoolean(),
                    Instant.parse(node.get("created_at").asText()),
                    Instant.parse(node.get("updated_at").asText()));
        } catch (JsonProcessingException | RuntimeException e) {
            // Missing keys surface as NullPointerException; bad values as DomainValidationException.
            throw new StorageException("stored todo is not a valid todo: " + json, e);
        }
    }
}
