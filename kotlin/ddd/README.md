# Todo API in Kotlin: Domain-Driven Design

This service implements the Todo API from [API.md](../../API.md) with Ktor 3 (Netty) and kotlinx.serialization, organized around one bounded context, `todo`, as described in [ARCHITECTURE.md](../../ARCHITECTURE.md). A `Todo` aggregate root enforces its own invariants. Value objects (`TodoId`, `Title`, `Description`) validate themselves on construction. The aggregate records domain events, and an application service publishes them after each save. The domain package imports no framework code. `Main.kt` wires everything by hand. Storage is in memory by default; `STORAGE=sqlite` or `STORAGE=redis` picks a persistent repository. Default port: 9002, bound to `127.0.0.1`.

## Directory tree

```
ddd/
  build.gradle.kts                          build: Kotlin JVM, serialization plugin, Ktor, sqlite-jdbc, Jedis, JUnit 5
  settings.gradle.kts                       build: project name
  gradlew, gradlew.bat, gradle/wrapper/     build: Gradle wrapper (pins Gradle 9.9.2)
  .gitignore                                ignores build/, .gradle/, .kotlin/, .idea/, bin/, todos.db*
  src/main/kotlin/todos/
    Main.kt                                 composition root: picks the repository from STORAGE, starts Netty
    todo/                                   bounded context
      domain/
        Todo.kt                             aggregate root: behavior methods, private setters, pending events
        TodoId.kt                           value object: positive id
        Title.kt                            value object: trimmed, 1-200 characters
        Description.kt                      value object: at most 2000 characters
        TodoEvents.kt                       domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
        Errors.kt                           domain errors: InvalidTodoException, TodoNotFoundException
        TodoRepository.kt                   repository interface (whole aggregates)
      application/
        TodoApplicationService.kt           application service: load, call behavior, save, publish
        Commands.kt                         commands: CreateTodoCommand, UpdateTodoCommand
        TodoEventPublisher.kt               port for publishing events
      infrastructure/
        LoggingTodoEventPublisher.kt        infrastructure: publishes events to the log
        persistence/
          InMemoryTodoRepository.kt         infrastructure: repository over locked snapshots
          SqliteTodoRepository.kt           infrastructure: repository over SQLite (JDBC)
          RedisTodoRepository.kt            infrastructure: repository over Redis (Jedis)
        http/
          TodoRoutes.kt                     infrastructure: Ktor routes, error-to-status mapping
          RequestParsing.kt                 infrastructure: JSON body and path id parsing, type checks
          TodoJson.kt                       infrastructure: aggregate -> snake_case JSON
  src/main/resources/logback.xml            log config
  src/test/kotlin/todos/todo/
    domain/ValueObjectsTest.kt              tests: value object validation
    domain/TodoTest.kt                      tests: aggregate behavior and events
    application/TodoApplicationServiceTest.kt  tests: application service
    infrastructure/persistence/
      TodoRepositoryContract.kt             tests: behavior shared by all three repositories
      InMemoryTodoRepositoryTest.kt         tests: contract against the in-memory repository
      SqliteTodoRepositoryTest.kt           tests: contract plus reopen-the-file, on a temp file
      RedisTodoRepositoryTest.kt            tests: contract plus new-client; skipped when Redis is down
```

## How the architecture is applied

- **Aggregate root.** `domain/Todo.kt` has a private constructor. Every property has `private set`. Changes go through `rename`, `changeDescription`, `complete`, `reopen`, and `delete`. `Todo.create` builds new aggregates; `Todo.reconstitute` rebuilds stored ones without recording events. Each behavior skips no-op changes: completing a completed todo records nothing and keeps `updatedAt`.
- **Value objects.** `Title`, `Description`, and `TodoId` are `@JvmInline value class`es. They have a distinct type at compile time, so a `Title` cannot be passed where a `Description` is expected, and they are a bare `String`/`Long` at runtime. `Title` and `Description` have private constructors and a validating `of` factory. `TodoId` validates in `init`. An invalid instance cannot be constructed.
- **Domain events.** Behavior methods append to `pendingEvents` (`domain/TodoEvents.kt` defines a `sealed interface`). `TodoApplicationService.commit` saves the aggregate first, then calls `pullEvents()` and passes the result to `TodoEventPublisher`. `infrastructure/LoggingTodoEventPublisher.kt` logs each event through SLF4J. A description change records no event because ARCHITECTURE.md lists none for it.
- **Repository.** `domain/TodoRepository.kt` works in whole aggregates: `nextId`, `findById`, `findAll`, `save`, `delete`. `infrastructure/persistence/InMemoryTodoRepository.kt` stores a private `Record` snapshot and rebuilds a fresh `Todo` on every load. A loaded aggregate is not shared between requests, and changes only count after `save`.
- **Ubiquitous language.** `TodoApplicationService.updateTodo` turns the PATCH fields into domain verbs: `title` becomes `rename`, `completed: true` becomes `complete()`, `completed: false` becomes `reopen()`. It builds every value object before calling any behavior, so one invalid field rejects the whole patch.
- **Ids never reused.** `createTodo` builds `Title` and `Description` before calling `repository.nextId()`, so a rejected request does not consume an id.
- **Infrastructure on the outside.** `infrastructure/http` depends on `application` and `domain`; `domain` imports only `java.time`. `RequestParsing.kt` reads bodies as `JsonObject` so it can return 400 for malformed JSON or wrong types, and tell an absent PATCH field from a present one. `TodoRoutes.kt` maps `InvalidTodoException` and `InvalidRequestException` to 400 and `TodoNotFoundException` to 404.
- **Composition root.** `Main.kt` builds the repository and publisher, passes them to `TodoApplicationService`, and registers the routes. Constructor parameters do the job a DI framework would.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Netty receives the request. Ktor matches `patch("/{id}")` in `infrastructure/http/TodoRoutes.kt`.
2. `call.todoId()` parses `"1"` with `toLongOrNull()` and requires it to be positive. `abc`, `0`, and `-1` become a 400.
3. `parseObject(call.receiveText())` gives a `JsonObject`. `optionalBoolean("completed")` returns `true`, and the absent `title`/`description` come back as `null`. The route builds `UpdateTodoCommand(id = 1, completed = true)`.
4. `TodoApplicationService.updateTodo` wraps the id in `TodoId(1)` and loads the aggregate with `repository.findById`. The repository `Main.kt` chose reads the stored state (a `Record`, a SQLite row, or Redis JSON) and calls `Todo.reconstitute`. A missing id throws `TodoNotFoundException` (404).
5. With no title or description to validate, the service calls `todo.complete(at)`. The aggregate sets `completed = true`, updates `updatedAt`, and records `TodoCompleted`.
6. `commit` calls `repository.save(todo)`, which writes the new state (a `Record`, an upserted row, or a new JSON value). It then publishes `pullEvents()`, and `LoggingTodoEventPublisher` logs `domain event: TodoCompleted(...)`.
7. The route serializes the aggregate with `todoJson` (snake_case keys, RFC 3339 timestamps from `Instant.toString()`) and responds 200 with `Content-Type: application/json`.

## Storage backends

`domain/TodoRepository.kt` is the interface. Three classes in `infrastructure/persistence/` implement it, and `repositoryFromEnv()` in `Main.kt` picks one from `STORAGE`. An unknown value prints an error and exits with status 2. The schema and key layout follow the Storage section of [API.md](../../API.md).

| `STORAGE` | Class | Library | Settings |
|---|---|---|---|
| `memory` (default) | `InMemoryTodoRepository` | none | data is lost on restart |
| `sqlite` | `SqliteTodoRepository` | `org.xerial:sqlite-jdbc` 3.54.1.0, plain JDBC | `SQLITE_PATH`, default `todos.db` in the working directory |
| `redis` | `RedisTodoRepository` | `redis.clients:jedis` 7.1.0 (`JedisPooled`) | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:kotlin:ddd:` |

Every repository stores the aggregate's state only: value objects are unwrapped to `String`/`Long`, and pending events are never persisted. Loading calls `Todo.reconstitute` with freshly built `TodoId`, `Title`, and `Description`, so a loaded aggregate carries no events and is not shared between requests.

- **SQLite.** One row per aggregate in the `todos` table from API.md. `completed` is 0/1 and timestamps are RFC 3339 text. The domain reserves an id with `nextId()` before the first `save`, so ids cannot come from inserting into `todos`. Instead `nextId()` inserts into a one-column `todo_ids` table (`INTEGER PRIMARY KEY AUTOINCREMENT`), reads the id, and deletes the row. SQLite's sequence keeps the value, so ids are never reused, including after a restart. API.md allows this sequence table. `save` is an upsert (`INSERT ... ON CONFLICT(id) DO UPDATE`), because the repository does not track whether an aggregate is new. Both tables are created on startup. One JDBC connection is shared under a lock, since a `Connection` is not thread-safe and Netty serves requests on several threads.
- **Redis.** `nextId()` is `INCR <prefix>next_id`. `save` writes `<prefix>todo:<id>` (the state as JSON, same fields as the API resource) and adds the id to the `<prefix>ids` sorted set in one `MULTI`/`EXEC`. `findAll` reads ids with `ZRANGE` and the todos with one `MGET`. `delete` removes the key and the set member in one transaction. `JedisPooled` takes a pooled connection per command, so the repository needs no lock.
- **Interface unchanged.** `TodoRepository` was not modified. `nextId()` returning a bare `TodoId` already fits a database sequence. Kotlin has no checked exceptions, so a JDBC `SQLException` or Jedis connection error propagates through the application service without a new signature. Ktor turns it into a 500.

Files changed to add storage: `infrastructure/persistence/SqliteTodoRepository.kt` and `RedisTodoRepository.kt` (new), `Main.kt`, `build.gradle.kts`, `.gitignore`, and the new tests under `src/test/kotlin/todos/todo/infrastructure/persistence/`. Nothing in `domain/` or `application/` changed, and neither package imports JDBC, Jedis, or Ktor.

## Running locally

Prerequisites: JDK 21. The Gradle wrapper (`./gradlew`) downloads Gradle 9.9.2 on first use. On macOS:

```bash
brew install --cask temurin@21
export JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home
```

`JAVA_HOME` makes Gradle itself run on JDK 21, which matches `jvmToolchain(21)` in `build.gradle.kts`. Verified with Gradle 9.9.2, Kotlin 2.4.21, Ktor 3.2.0, kotlinx.serialization 1.9.0, sqlite-jdbc 3.54.1.0, and Jedis 7.1.0 on Temurin 21.

```bash
./gradlew run              # serves on 127.0.0.1:9002, in-memory storage
PORT=9100 ./gradlew run    # different port
./gradlew test             # value object, aggregate, application service, and repository tests
```

Persistent storage:

```bash
STORAGE=sqlite ./gradlew run                       # writes ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db ./gradlew run

(cd ../.. && docker compose up -d)                 # Redis on localhost:6380
STORAGE=redis ./gradlew run                        # keys under todos:kotlin:ddd:
```

The Redis repository tests use `REDIS_URL` (default `redis://localhost:6380`) and are skipped when Redis is not reachable.

Requests:

```bash
curl -s localhost:9002/todos
curl -s -X POST localhost:9002/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:9002/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:9002/todos/1
```

Smoke test (against an empty store). SQLite and Redis keep data between runs, so reset them first:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:kotlin:ddd:
../../smoke_test.sh http://localhost:9002
```
