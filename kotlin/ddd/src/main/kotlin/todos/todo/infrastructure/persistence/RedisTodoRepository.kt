package todos.todo.infrastructure.persistence

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import redis.clients.jedis.JedisPooled
import todos.todo.domain.Description
import todos.todo.domain.Title
import todos.todo.domain.Todo
import todos.todo.domain.TodoId
import todos.todo.domain.TodoRepository

/**
 * Stores Todo aggregates in Redis. Keys (see API.md):
 * - `<prefix>next_id`: counter, `nextId` INCRs it
 * - `<prefix>todo:<id>`: the aggregate's state as JSON, same shape as the API resource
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
    private data class Snapshot(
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

    override fun nextId(): TodoId = TodoId(redis.incr(nextIdKey))

    override fun findById(id: TodoId): Todo? = redis.get(todoKey(id.value))?.let(::decode)

    override fun findAll(): List<Todo> {
        val ids = redis.zrange(idsKey, 0, -1)
        if (ids.isEmpty()) return emptyList()
        // A todo deleted between ZRANGE and MGET comes back as null; skip it.
        return redis.mget(*ids.map { todoKey(it.toLong()) }.toTypedArray()).mapNotNull { it?.let(::decode) }
    }

    override fun save(todo: Todo) {
        val id = todo.id.value
        // MULTI/EXEC so readers never see the id in the index without its JSON.
        redis.multi().use { tx ->
            tx.set(todoKey(id), encode(todo))
            tx.zadd(idsKey, id.toDouble(), id.toString())
            tx.exec()
        }
    }

    override fun delete(id: TodoId) {
        redis.multi().use { tx ->
            tx.del(todoKey(id.value))
            tx.zrem(idsKey, id.value.toString())
            tx.exec()
        }
    }

    override fun close() = redis.close()

    private fun encode(todo: Todo): String = Json.encodeToString(
        Snapshot.serializer(),
        Snapshot(
            id = todo.id.value,
            title = todo.title.value,
            description = todo.description.value,
            completed = todo.completed,
            createdAt = todo.createdAt.toString(),
            updatedAt = todo.updatedAt.toString(),
        ),
    )

    private fun decode(json: String): Todo {
        val s = Json.decodeFromString(Snapshot.serializer(), json)
        return Todo.reconstitute(
            id = TodoId(s.id),
            title = Title.of(s.title),
            description = Description.of(s.description),
            completed = s.completed,
            createdAt = Instant.parse(s.createdAt),
            updatedAt = Instant.parse(s.updatedAt),
        )
    }
}
