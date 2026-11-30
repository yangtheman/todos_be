package todos

import io.ktor.server.engine.embeddedServer
import io.ktor.server.netty.Netty
import io.ktor.server.routing.routing
import java.net.URI
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlin.system.exitProcess
import redis.clients.jedis.JedisPooled
import todos.adapter.http.todoRoutes
import todos.adapter.persistence.InMemoryTodoRepository
import todos.adapter.persistence.RedisTodoRepository
import todos.adapter.persistence.SqliteTodoRepository
import todos.usecase.CreateTodo
import todos.usecase.DeleteTodo
import todos.usecase.GetTodo
import todos.usecase.ListTodos
import todos.usecase.TodoRepository
import todos.usecase.UpdateTodo

/** Composition root: the only place that knows every concrete type. */
fun main() {
    val port = System.getenv("PORT")?.toIntOrNull() ?: 9001

    val repository = repositoryFromEnv()
    val now = { Instant.now().truncatedTo(ChronoUnit.MILLIS) }

    val listTodos = ListTodos(repository)
    val getTodo = GetTodo(repository)
    val createTodo = CreateTodo(repository, now)
    val updateTodo = UpdateTodo(repository, now)
    val deleteTodo = DeleteTodo(repository)

    embeddedServer(Netty, port = port, host = "127.0.0.1") {
        routing {
            todoRoutes(listTodos, getTodo, createTodo, updateTodo, deleteTodo)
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
            System.getenv("REDIS_PREFIX") ?: "todos:kotlin:clean:",
        )
        else -> {
            System.err.println("unknown STORAGE \"$storage\": expected memory, sqlite or redis")
            exitProcess(2)
        }
    }
