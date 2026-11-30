package todos.todo.infrastructure.persistence

import java.net.URI
import java.util.UUID
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import org.junit.jupiter.api.Assumptions.assumeTrue
import redis.clients.jedis.JedisPooled
import todos.todo.domain.TodoId

/** Runs against REDIS_URL (default redis://localhost:6380). Skipped when Redis is not reachable. */
class RedisTodoRepositoryTest : TodoRepositoryContract() {
    private val url = URI(System.getenv("REDIS_URL") ?: "redis://localhost:6380")

    // A fresh prefix per test keeps tests apart from each other and from a running server.
    private val prefix = "todos:kotlin:ddd:test:${UUID.randomUUID()}:"

    private fun open(): RedisTodoRepository {
        assumeTrue(reachable, "Redis not reachable at $url")
        return RedisTodoRepository(JedisPooled(url), prefix)
    }

    override fun openEmpty() = open()

    @AfterTest
    fun deleteKeys() {
        if (!reachable) return
        JedisPooled(url).use { redis ->
            val keys = redis.keys("$prefix*")
            if (keys.isNotEmpty()) redis.del(*keys.toTypedArray())
        }
    }

    @Test
    fun `data and the id counter survive a new client`() {
        open().use { first ->
            first.saveNew("a")
            first.delete(first.saveNew("b").id)
        }

        open().use { second ->
            assertEquals(listOf("a"), second.findAll().map { it.title.value })
            assertEquals(TodoId(3), second.nextId())
        }
    }

    private companion object {
        val reachable: Boolean by lazy {
            runCatching {
                JedisPooled(URI(System.getenv("REDIS_URL") ?: "redis://localhost:6380")).use { it.ping() }
            }.isSuccess
        }
    }
}
