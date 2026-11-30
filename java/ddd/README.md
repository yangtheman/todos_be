# Todo API: Java, Domain-Driven Design

A Spring Boot 3 service implementing the Todo API in [../../API.md](../../API.md), organized around one bounded context, `todo`, using tactical DDD patterns (see [../../ARCHITECTURE.md](../../ARCHITECTURE.md)). The `Todo` aggregate and its value objects hold every business rule; an application service loads, changes, saves, and publishes events; infrastructure supplies HTTP, storage, and a logging event publisher. The `domain` and `application` packages have no Spring or Jackson imports. Storage is in memory by default; `STORAGE=sqlite` or `STORAGE=redis` switches to a persistent backend (see [Storage backends](#storage-backends)). The server listens on `127.0.0.1`, default port 8902.

## Directory tree

```
ddd/
  pom.xml                                      build: Spring Boot 3.4 parent, web + test starters, sqlite-jdbc, Jedis, Java 21
  .gitignore                                   ignores target/ and todos.db*
  src/main/resources/application.properties    config: bind 127.0.0.1, port (PORT, default 8902), ISO-8601 dates
  src/main/resources/META-INF/spring.factories registers UnknownStorageFailureAnalyzer
  src/main/java/com/example/todos/
    TodosApplication.java                      bootstrap: Spring Boot main
    todo/                                      bounded context
      domain/
        Todo.java                              aggregate root: create, rename, changeDescription, complete, reopen, delete
        TodoId.java                            value object: positive id
        Title.java                             value object: trimmed, 1-200 characters
        Description.java                       value object: 0-2000 characters
        TodoEvent.java                         domain events: sealed interface with TodoCreated, TodoRenamed,
                                               TodoCompleted, TodoReopened, TodoDeleted
        TodoRepository.java                    repository interface (whole aggregates)
        DomainValidationException.java         domain error: invalid value
        TodoNotFoundException.java             domain error: unknown id
      application/
        TodoApplicationService.java            application service: load, call domain verbs, save, publish
        CreateTodoCommand.java                 command DTO
        UpdateTodoCommand.java                 command DTO (null field = not part of the update)
        DomainEventPublisher.java              port: publishes events after save
      infrastructure/
        TodoConfiguration.java                 wiring: picks the repository from STORAGE, builds publisher and service
        UnknownStorageException.java           wiring: STORAGE is not memory/sqlite/redis
        UnknownStorageFailureAnalyzer.java     wiring: prints that error as a short startup failure
        persistence/InMemoryTodoRepository.java  repository implementation: snapshots in a ConcurrentHashMap
        persistence/SqliteTodoRepository.java    repository implementation: SQLite rows over JDBC
        persistence/RedisTodoRepository.java     repository implementation: Redis JSON values via Jedis
        persistence/StorageException.java        unchecked wrapper for driver errors (-> 500)
        events/LoggingDomainEventPublisher.java  event publisher: logs each event via SLF4J
        web/TodoController.java                HTTP interface: JSON type checks, builds commands
        web/TodoResponse.java                  HTTP interface: aggregate -> JSON (snake_case keys)
        web/ErrorBody.java                     HTTP interface: {"error": "..."}
        web/ApiExceptionHandler.java           HTTP interface: exceptions -> 400/404
        web/BadRequestException.java           HTTP interface: bad JSON shape, types, or path id
  src/test/java/com/example/todos/todo/
    domain/TitleTest.java                      unit test: Title and Description rules
    domain/TodoTest.java                       unit test: aggregate behavior and recorded events
    application/TodoApplicationServiceTest.java  unit test: service with fake repository and publisher
    infrastructure/persistence/
      TodoRepositoryContract.java              repository tests: behavior shared by all three implementations
      InMemoryTodoRepositoryTest.java          runs the contract against the in-memory map
      SqliteTodoRepositoryTest.java            runs the contract on a temp file, plus a reopen test
      RedisTodoRepositoryTest.java             runs the contract on REDIS_URL; skipped if Redis is unreachable
```

## How the architecture is applied

- **Bounded context first.** Everything lives under `com.example.todos.todo`, split into `domain`, `application`, and `infrastructure`. A second context would be a sibling package with its own three layers.
- **Aggregate root with intention-revealing methods.** `domain/Todo.java` has private fields, a private constructor, and no setters. State changes only through `rename`, `changeDescription`, `complete`, `reopen`, and `delete`. `complete()` on a completed todo does nothing and records no event.
- **Self-validating value objects.** `Title`, `Description`, and `TodoId` are records whose compact constructors reject bad input with `DomainValidationException`. `Title` trims and counts Unicode code points. Code that holds a `Title` never re-checks it.
- **Domain events.** Each behavior method appends an event from the sealed `TodoEvent` interface to a pending list. `TodoApplicationService.saveAndPublish` saves first, then calls `todo.pullEvents()` and hands the events to `DomainEventPublisher`. `LoggingDomainEventPublisher` logs them. `changeDescription` records no event because ARCHITECTURE.md defines none for it.
- **Repository of whole aggregates.** `domain/TodoRepository.java` declares `nextId`, `findById`, `findAll`, `save`, `delete`. `InMemoryTodoRepository` stores immutable snapshots (the SQLite and Redis implementations do the same with rows and JSON) and rebuilds a fresh `Todo` on each read through `Todo.reconstitute`, so changes to a loaded aggregate take effect only on `save`, as with a database.
- **Ubiquitous language.** `TodoApplicationService.updateTodo` turns a patch into verbs: a title becomes `rename`, a description becomes `changeDescription`, `completed: true` becomes `complete`, `completed: false` becomes `reopen`.
- **Domain and application stay framework-free.** `infrastructure/TodoConfiguration.java` builds every object with `new` inside `@Bean` methods. `TodoController` and `TodoResponse` are the only places JSON appears.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Spring routes the request to `TodoController.update` (`infrastructure/web/TodoController.java`). Jackson parses the body into a `JsonNode`; invalid JSON raises `HttpMessageNotReadableException`, which `ApiExceptionHandler` turns into 400.
2. `parseId("1")` returns `1L`; a non-integer throws `BadRequestException` (400). `completed` must be a JSON boolean, `title` and `description` strings when present.
3. The controller calls `todos.updateTodo(new UpdateTodoCommand(1, null, null, true))`.
4. `TodoApplicationService.updateTodo` builds `new TodoId(1)` (zero or negative throws `DomainValidationException`, 400), then loads the aggregate with `repository.findById`, or throws `TodoNotFoundException` (404).
5. Because `completed` is `true`, it calls `todo.complete(now)`. The aggregate sets `completed`, updates `updatedAt`, and records `TodoCompleted`.
6. `repository.save(todo)` stores the aggregate's state: a snapshot in memory, an upsert row in SQLite, or a JSON value in Redis.
7. `publisher.publish(todo.pullEvents())` logs `TodoCompleted` through `LoggingDomainEventPublisher`.
8. The controller maps the aggregate to `TodoResponse`, unwrapping the value objects, and Spring writes JSON with status 200.

## Storage backends

`infrastructure/TodoConfiguration.java`, method `todoRepository`, reads `STORAGE` and returns one of three implementations of `domain/TodoRepository`. The application service receives the interface and never learns which one it got. Unknown values stop startup with `unknown STORAGE value '...'; expected memory, sqlite, or redis`.

| `STORAGE` | Class | Library | Settings |
|-----------|-------|---------|----------|
| `memory` (default) | `InMemoryTodoRepository` | JDK `ConcurrentHashMap` | none; data is lost on restart |
| `sqlite` | `SqliteTodoRepository` | `org.xerial:sqlite-jdbc` 3.47.1.0, plain JDBC via `DriverManager` | `SQLITE_PATH`, default `todos.db` in the working directory |
| `redis` | `RedisTodoRepository` | `redis.clients:jedis` 5.2.0 (`JedisPooled`) | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:java:ddd:` |

Library versions come from the Spring Boot 3.4.1 BOM. No Spring JDBC or Spring Data starter is used, so Spring does not try to configure a `DataSource` when `STORAGE=memory`.

All three store plain values and rebuild a fresh aggregate on each read with `Todo.reconstitute`, which records no events. The value objects (`TodoId`, `Title`, `Description`) re-check their rules when a row or JSON value is loaded. As with the in-memory snapshots, changing a loaded `Todo` has no effect until `save()`.

**SQLite.** On startup the adapter creates the `todos` table from [API.md](../../API.md) and a `todo_sequence` table holding one counter. The repository hands out ids with `nextId()` before `save()`, so `nextId()` runs `UPDATE todo_sequence SET last_id = last_id + 1 ... RETURNING last_id`; the counter never goes down, so ids are not reused after a delete or a restart. `save()` is an `INSERT ... ON CONFLICT (id) DO UPDATE`. `completed` is stored as `0`/`1` and timestamps as `Instant.toString()` (RFC 3339, UTC). The adapter holds one JDBC connection and its methods are `synchronized`, because a `Connection` is not safe for concurrent use.

**Redis.** Keys follow API.md: `INCR <prefix>next_id` allocates ids, `<prefix>todo:<id>` holds the aggregate as JSON with the API's field names, and `<prefix>ids` is a sorted set with score = id. `findAll()` reads `ZRANGE` then `MGET`. `save()` and `delete()` write the JSON key and the sorted set inside one `MULTI`/`EXEC`. The constructor sends `PING`, so a wrong `REDIS_URL` fails at startup.

**Errors.** `TodoRepository` methods declare no checked exceptions. Java's `SQLException` is checked, so the adapters wrap driver errors in the unchecked `StorageException`; Spring turns it into a 500. That kept the domain interface unchanged: Java lets an unchecked exception cross an interface that doesn't mention it.

**Files changed to add storage:** `pom.xml`, `.gitignore`, `application.properties` (bind address), `META-INF/spring.factories`, `infrastructure/TodoConfiguration.java`, and new files in `infrastructure/` and `infrastructure/persistence/`. Nothing in `domain/` or `application/` changed, including `TodoRepository.java`.

## Running locally

Prerequisites: JDK 21 and Maven. Verified with Temurin 21.0.13 and Maven 3.10.2. If Maven picks up a newer default JDK, point `JAVA_HOME` at 21 first.

```bash
brew install openjdk@21 maven
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
```

Run (from this directory):

```bash
mvn spring-boot:run                 # listens on 8902
PORT=9999 mvn spring-boot:run       # override the port
mvn test                            # unit + repository tests (Redis tests skip if Redis is down)

STORAGE=sqlite mvn spring-boot:run                        # ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db mvn spring-boot:run

docker compose up -d                                      # from the repo root: Redis on 6380
STORAGE=redis mvn spring-boot:run                         # keys under todos:java:ddd:
```

Or build the jar once and run it: `mvn -DskipTests package && STORAGE=sqlite java -jar target/todos-ddd-0.0.1-SNAPSHOT.jar`.

Try it:

```bash
curl -s localhost:8902/todos
curl -s -X POST localhost:8902/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8902/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8902/todos/1
```

Smoke test against a freshly started server (event log lines appear in the server output). SQLite and Redis keep data between runs, so reset first (stop the server before resetting SQLite):

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:java:ddd:
../../smoke_test.sh http://localhost:8902
```
