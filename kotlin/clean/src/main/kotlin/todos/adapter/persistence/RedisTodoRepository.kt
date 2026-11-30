package todos.adapter.persistence

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import redis.clients.jedis.JedisPooled
import redis.clients.jedis.params.SetParams
import todos.entity.Todo
import todos.usecase.TodoRepository

/**
 * Implements the use-case port over Redis. Keys (see API.md):
 * - `<prefix>next_id`: counter, INCR allocates an id
 * - `<prefix>todo:<id>`: the todo as JSON, same shape as the API resource
 * - `<prefix>ids`: sorted set, member and score = id, so ZRANGE returns id order
 *
 * JedisPooled borrows a connection from its pool per command, so it is safe to share
 * across Netty's request threads without a lock.
 */
class RedisTodoRepository(
    private val redis: JedisPooled,
    private val prefix: String,
) : TodoRepository, AutoCloseable {
    /** Stored JSON. Field names match the API resource, not Kotlin naming. */
    @Serializable
    private data class StoredTodo(
        val id: Long,
        val title: String,
        val description: String,
        val completed: Boolean,
        @SerialName("created_at") val createdAt: String,
        @SerialName("updated_at") val updatedAt: String,
    )

    private val idsKey = "${prefix}ids"
    private val nextIdKey = "${prefix}next_id"

    private fun todoKey(id: Long) = "${prefix}todo:$id"

    override fun findAll(): List<Todo> {
        val ids = redis.zrange(idsKey, 0, -1)
        if (ids.isEmpty()) return emptyList()
        // A todo deleted between ZRANGE and MGET comes back as null; skip it.
        return redis.mget(*ids.map { todoKey(it.toLong()) }.toTypedArray()).mapNotNull { it?.let(::decode) }
    }

    override fun findById(id: Long): Todo? = redis.get(todoKey(id))?.let(::decode)

    override fun add(todo: Todo): Todo {
        val stored = todo.copy(id = redis.incr(nextIdKey))
        // MULTI/EXEC so readers never see the id in the index without its JSON.
        redis.multi().use { tx ->
            tx.set(todoKey(stored.id), encode(stored))
            tx.zadd(idsKey, stored.id.toDouble(), stored.id.toString())
            tx.exec()
        }
        return stored
    }

    override fun update(todo: Todo) {
        // XX: only overwrite an existing key, so a todo deleted mid-request is not revived.
        redis.set(todoKey(todo.id), encode(todo), SetParams().xx())
    }

    override fun delete(id: Long): Boolean {
        val removed = redis.multi().use { tx ->
            val deleted = tx.del(todoKey(id))
            tx.zrem(idsKey, id.toString())
            tx.exec()
            deleted.get()
        }
        return removed > 0
    }

    override fun close() = redis.close()

    private fun encode(todo: Todo): String = Json.encodeToString(
        StoredTodo.serializer(),
        StoredTodo(
            id = todo.id,
            title = todo.title,
            description = todo.description,
            completed = todo.completed,
            createdAt = todo.createdAt.toString(),
            updatedAt = todo.updatedAt.toString(),
        ),
    )

    private fun decode(json: String): Todo {
        val s = Json.decodeFromString(StoredTodo.serializer(), json)
        return Todo(s.id, s.title, s.description, s.completed, Instant.parse(s.createdAt), Instant.parse(s.updatedAt))
    }
}
