package com.example.todos.adapter.persistence;

import com.example.todos.entity.Todo;
import com.example.todos.usecase.TodoRepository;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import redis.clients.jedis.AbstractTransaction;
import redis.clients.jedis.JedisPooled;
import redis.clients.jedis.exceptions.JedisException;

import java.net.URI;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * Stores todos in Redis. Keys, under a configurable prefix:
 *   next_id     string      INCR allocates an id; never decremented, so ids aren't reused
 *   todo:{id}   string      the todo as JSON, same shape as the API resource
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
    public long nextId() {
        return call(() -> redis.incr(prefix + "next_id"));
    }

    @Override
    public Optional<Todo> findById(long id) {
        String json = call(() -> redis.get(todoKey(id)));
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
        String json = toJson(todo);
        call(() -> {
            // MULTI/EXEC so the JSON and the index entry are written together.
            try (AbstractTransaction tx = redis.multi()) {
                tx.set(todoKey(todo.id()), json);
                tx.zadd(prefix + "ids", todo.id(), Long.toString(todo.id()));
                return tx.exec();
            }
        });
    }

    @Override
    public boolean delete(long id) {
        return call(() -> {
            try (AbstractTransaction tx = redis.multi()) {
                tx.del(todoKey(id));
                tx.zrem(prefix + "ids", Long.toString(id));
                List<Object> results = tx.exec();
                return (Long) results.get(0) > 0;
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

    // Entity <-> JSON with the API's snake_case keys and RFC 3339 timestamps.
    static String toJson(Todo todo) {
        ObjectNode node = JSON.createObjectNode()
                .put("id", todo.id())
                .put("title", todo.title())
                .put("description", todo.description())
                .put("completed", todo.completed())
                .put("created_at", todo.createdAt().toString())
                .put("updated_at", todo.updatedAt().toString());
        return node.toString();
    }

    static Todo fromJson(String json) {
        try {
            JsonNode node = JSON.readTree(json);
            return new Todo(
                    node.get("id").asLong(),
                    node.get("title").asText(),
                    node.get("description").asText(),
                    node.get("completed").asBoolean(),
                    Instant.parse(node.get("created_at").asText()),
                    Instant.parse(node.get("updated_at").asText()));
        } catch (JsonProcessingException | RuntimeException e) {
            // Missing keys surface as NullPointerException; bad values as ValidationException.
            throw new StorageException("stored todo is not a valid todo: " + json, e);
        }
    }
}
