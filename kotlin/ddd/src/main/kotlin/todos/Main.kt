package todos

import io.ktor.server.engine.embeddedServer
import io.ktor.server.netty.Netty
import io.ktor.server.routing.routing
import java.net.URI
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlin.system.exitProcess
import redis.clients.jedis.JedisPooled
import todos.todo.application.TodoApplicationService
import todos.todo.domain.TodoRepository
import todos.todo.infrastructure.LoggingTodoEventPublisher
import todos.todo.infrastructure.http.todoRoutes
import todos.todo.infrastructure.persistence.InMemoryTodoRepository
import todos.todo.infrastructure.persistence.RedisTodoRepository
import todos.todo.infrastructure.persistence.SqliteTodoRepository

/** Composition root: builds the infrastructure and hands it to the application service. */
fun main() {
    val port = System.getenv("PORT")?.toIntOrNull() ?: 9002

    val service = TodoApplicationService(
        repository = repositoryFromEnv(),
        publisher = LoggingTodoEventPublisher(),
        now = { Instant.now().truncatedTo(ChronoUnit.MILLIS) },
    )

    embeddedServer(Netty, port = port, host = "127.0.0.1") {
        routing {
            todoRoutes(service)
        }
    }.start(wait = true)
}

/** Picks the storage adapter from STORAGE (see API.md, "Storage"). Nothing else knows which one is active. */
private fun repositoryFromEnv(): TodoRepository =
    when (val storage = System.getenv("STORAGE") ?: "memory") {
        "memory" -> InMemoryTodoRepository()
        "sqlite" -> SqliteTodoRepository(System.getenv("SQLITE_PATH") ?: "todos.db")
        "redis" -> RedisTodoRepository(
            JedisPooled(URI(System.getenv("REDIS_URL") ?: "redis://localhost:6380")),
            System.getenv("REDIS_PREFIX") ?: "todos:kotlin:ddd:",
        )
        else -> {
            System.err.println("unknown STORAGE \"$storage\": expected memory, sqlite or redis")
            exitProcess(2)
        }
    }
