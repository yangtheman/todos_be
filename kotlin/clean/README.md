# Todo API in Kotlin: Clean Architecture

This service implements the Todo API from [API.md](../../API.md) with Ktor 3 (Netty) and kotlinx.serialization, arranged as the Clean Architecture layers in [ARCHITECTURE.md](../../ARCHITECTURE.md). The code is split into four packages: `entity`, `usecase`, `adapter.http`, and `adapter.persistence`. Imports only point inward. `entity` and `usecase` import nothing from Ktor or kotlinx.serialization. `Main.kt` wires the concrete classes together by hand, without a DI framework. Storage is in memory by default; `STORAGE=sqlite` or `STORAGE=redis` picks a persistent adapter. Default port: 9001, bound to `127.0.0.1`.

## Directory tree

```
clean/
  build.gradle.kts                      build: Kotlin JVM, serialization plugin, Ktor, sqlite-jdbc, Jedis, JUnit 5
  settings.gradle.kts                   build: project name
  gradlew, gradlew.bat, gradle/wrapper/ build: Gradle wrapper (pins Gradle 9.9.2)
  .gitignore                            ignores build/, .gradle/, .kotlin/, .idea/, bin/, todos.db*
  src/main/kotlin/todos/
    Main.kt                             frameworks & drivers: composition root, picks storage from STORAGE, starts Netty
    entity/
      Todo.kt                           entity: Todo data class, title/description rules, ValidationException
    usecase/
      TodoRepository.kt                 use case: repository port (interface owned by this layer)
      Dto.kt                            use case: input/output DTOs, TodoNotFoundException
      ListTodos.kt                      use case: list all todos
      GetTodo.kt                        use case: fetch one todo
      CreateTodo.kt                     use case: validate and store a new todo
      UpdateTodo.kt                     use case: apply a partial patch
      DeleteTodo.kt                     use case: remove a todo
    adapter/http/
      TodoRoutes.kt                     interface adapter: Ktor routes (controller), error-to-status mapping
      RequestParsing.kt                 interface adapter: JSON body and path id parsing, type checks
      TodoPresenter.kt                  interface adapter: presenter, TodoOutput -> snake_case JSON
    adapter/persistence/
      InMemoryTodoRepository.kt         interface adapter: implements TodoRepository with a locked sorted map
      SqliteTodoRepository.kt           interface adapter: implements TodoRepository over SQLite (JDBC)
      RedisTodoRepository.kt            interface adapter: implements TodoRepository over Redis (Jedis)
  src/main/resources/logback.xml        frameworks & drivers: log config
  src/test/kotlin/todos/
    entity/TodoTest.kt                  tests: entity rules
    usecase/UpdateTodoTest.kt           tests: UpdateTodo use case
    adapter/persistence/
      TodoRepositoryContract.kt         tests: behavior shared by all three adapters
      InMemoryTodoRepositoryTest.kt     tests: contract against the in-memory adapter
      SqliteTodoRepositoryTest.kt       tests: contract plus reopen-the-file, on a temp file
      RedisTodoRepositoryTest.kt        tests: contract plus new-client; skipped when Redis is down
```

## How the architecture is applied

- **Entities know nothing outside themselves.** `entity/Todo.kt` imports only `java.time.Instant`. It holds the rules from API.md: the title is trimmed and must be 1-200 characters, the description can be at most 2000. `Todo` is an immutable `data class`. `withTitle`/`withDescription` return validated copies, so a rejected change never leaves a half-updated object.
- **Use cases own their port.** `usecase/TodoRepository.kt` declares the storage interface that the use cases need. Each operation is its own class (`ListTodos`, `GetTodo`, `CreateTodo`, `UpdateTodo`, `DeleteTodo`) with one `execute` method. Each takes a plain DTO from `usecase/Dto.kt` and returns a `TodoOutput`. Failures are thrown as `ValidationException` or `TodoNotFoundException`. Kotlin has no checked exceptions, so outer layers catch the types they care about.
- **Time is injected.** `CreateTodo` and `UpdateTodo` take `now: () -> Instant` instead of calling the clock directly, so tests can pass a fixed time (`UpdateTodoTest.kt`).
- **Adapters translate.** `adapter/http/RequestParsing.kt` reads the body as a `JsonObject`, which lets it reject malformed JSON and wrong types with a 400. It also tells an absent PATCH field (`null` in `UpdateTodoInput`) apart from a field that is present. `TodoPresenter.kt` turns `TodoOutput` into `@Serializable` response classes with `@SerialName("created_at")`. `TodoRoutes.kt` maps exceptions to 400/404 in one `handleErrors` helper. `adapter/persistence/InMemoryTodoRepository.kt` implements the port. A single `synchronized` lock guards the map and the id counter because Netty serves requests on several threads.
- **Composition root.** `Main.kt` is the only file that names every concrete class. It builds the repository, passes it into each use case, and hands the use cases to `todoRoutes`. Constructor parameters do the job a DI framework would. With five objects, a framework would add more code than it saves.
- **Dependency direction.** `adapter.*` imports `usecase` and `entity`. `usecase` imports `entity`. `entity` imports neither. `UpdateTodoTest` uses the in-memory adapter as a test fixture only.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Netty receives the request. Ktor matches `patch("/{id}")` in `adapter/http/TodoRoutes.kt`.
2. `call.todoId()` (`RequestParsing.kt`) parses `"1"` with `toLongOrNull()` and requires it to be positive. `abc`, `0`, and `-1` throw `InvalidRequestException`, which becomes a 400.
3. `parseObject(call.receiveText())` parses the body into a `JsonObject`. `optionalBoolean("completed")` returns `true`. `optionalString("title")` and `optionalString("description")` return `null` because those keys are absent. The route builds `UpdateTodoInput(id = 1, completed = true)`.
4. `UpdateTodo.execute` (`usecase/UpdateTodo.kt`) loads the todo through the `TodoRepository` port, or throws `TodoNotFoundException` (404). It skips the null fields, applies `copy(completed = true)`, and sets `updatedAt = now()`.
5. `repository.update(todo)` goes to whichever adapter `Main.kt` chose. `InMemoryTodoRepository` replaces the map entry under its lock, `SqliteTodoRepository` runs an `UPDATE`, and `RedisTodoRepository` overwrites the `todo:1` key.
6. The use case returns a `TodoOutput`. `presentTodo` serializes it with snake_case keys and RFC 3339 timestamps (`Instant.toString()`). `respondJson` sends it with status 200 and `Content-Type: application/json`.

## Storage backends

`usecase/TodoRepository.kt` is the port. Three adapters in `adapter/persistence/` implement it, and `repositoryFromEnv()` in `Main.kt` picks one from `STORAGE`. An unknown value prints an error and exits with status 2. The schema and key layout follow the Storage section of [API.md](../../API.md).

| `STORAGE` | Class | Library | Settings |
|---|---|---|---|
| `memory` (default) | `InMemoryTodoRepository` | none | data is lost on restart |
| `sqlite` | `SqliteTodoRepository` | `org.xerial:sqlite-jdbc` 3.54.1.0, plain JDBC | `SQLITE_PATH`, default `todos.db` in the working directory |
| `redis` | `RedisTodoRepository` | `redis.clients:jedis` 7.1.0 (`JedisPooled`) | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:kotlin:clean:` |

- **SQLite.** One row per `Todo` in the `todos` table, created on startup with `CREATE TABLE IF NOT EXISTS`. `completed` is stored as 0/1 and timestamps as RFC 3339 text (`Instant.toString()`), parsed back with `Instant.parse`. `add` runs `INSERT ... RETURNING id`, so SQLite assigns the id. `AUTOINCREMENT` keeps a deleted id from coming back, including after a restart. `ResultSet.toTodo()` builds the entity with its constructor rather than `Todo.create`, because `create` would reset the id, `completed`, and timestamps. One JDBC connection is shared under a lock, since a `Connection` is not thread-safe and Netty serves requests on several threads.
- **Redis.** `add` allocates the id with `INCR <prefix>next_id`, then writes `<prefix>todo:<id>` (the todo as JSON, same fields as the API resource) and adds the id to the `<prefix>ids` sorted set in one `MULTI`/`EXEC`. `findAll` reads ids with `ZRANGE` and the todos with one `MGET`. `update` uses `SET ... XX` so it never recreates a deleted key. `delete` removes the key and the set member together and reports whether the key existed. `JedisPooled` takes a pooled connection per command, so the adapter needs no lock.
- **Interface unchanged.** The port was not modified. Kotlin has no checked exceptions, so a JDBC `SQLException` or Jedis connection error propagates through the use cases without a new signature. Ktor turns it into a 500.

Files changed to add storage: `adapter/persistence/SqliteTodoRepository.kt` and `RedisTodoRepository.kt` (new), `Main.kt`, `build.gradle.kts`, `.gitignore`, and the new tests under `src/test/kotlin/todos/adapter/persistence/`. Nothing in `entity/` or `usecase/` changed, and neither package imports JDBC, Jedis, or Ktor.

## Running locally

Prerequisites: JDK 21. The Gradle wrapper (`./gradlew`) downloads Gradle 9.9.2 on first use. On macOS:

```bash
brew install --cask temurin@21
export JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home
```

`JAVA_HOME` makes Gradle itself run on JDK 21, which matches `jvmToolchain(21)` in `build.gradle.kts`. Verified with Gradle 9.9.2, Kotlin 2.4.21, Ktor 3.2.0, kotlinx.serialization 1.9.0, sqlite-jdbc 3.54.1.0, and Jedis 7.1.0 on Temurin 21.

```bash
./gradlew run              # serves on 127.0.0.1:9001, in-memory storage
PORT=9100 ./gradlew run    # different port
./gradlew test             # entity, use-case, and adapter tests
```

Persistent storage:

```bash
STORAGE=sqlite ./gradlew run                       # writes ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db ./gradlew run

(cd ../.. && docker compose up -d)                 # Redis on localhost:6380
STORAGE=redis ./gradlew run                        # keys under todos:kotlin:clean:
```

The Redis adapter tests use `REDIS_URL` (default `redis://localhost:6380`) and are skipped when Redis is not reachable.

Requests:

```bash
curl -s localhost:9001/todos
curl -s -X POST localhost:9001/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:9001/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:9001/todos/1
```

Smoke test (against an empty store). SQLite and Redis keep data between runs, so reset them first:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:kotlin:clean:
../../smoke_test.sh http://localhost:9001
```
