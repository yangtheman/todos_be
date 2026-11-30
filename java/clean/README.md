# Todo API: Java, Clean Architecture

A Spring Boot 3 service implementing the Todo API in [../../API.md](../../API.md), organized as Clean Architecture layers (see [../../ARCHITECTURE.md](../../ARCHITECTURE.md)). The `entity` and `usecase` packages are plain Java with no Spring or Jackson imports. Spring appears only in `adapter` and `config`. Storage is in memory by default; `STORAGE=sqlite` or `STORAGE=redis` switches to a persistent backend (see [Storage backends](#storage-backends)). The server listens on `127.0.0.1`, default port 8901.

## Directory tree

```
clean/
  pom.xml                                   build: Spring Boot 3.4 parent, web + test starters, sqlite-jdbc, Jedis, Java 21
  .gitignore                                ignores target/ and todos.db*
  src/main/resources/application.properties framework config: bind 127.0.0.1, port (PORT, default 8901), ISO-8601 dates
  src/main/resources/META-INF/spring.factories  registers UnknownStorageFailureAnalyzer
  src/main/java/com/example/todos/
    entity/
      Todo.java                             entity: immutable record, title/description rules in the constructor
      ValidationException.java              entity: error for broken business rules
    usecase/
      TodoRepository.java                   port: storage interface owned by the use cases
      TodoNotFoundException.java            use case error: unknown id
      CreateTodoInput.java                  input DTO
      UpdateTodoInput.java                  input DTO (null field = unchanged)
      TodoOutput.java                       output DTO
      ListTodos.java                        use case
      GetTodo.java                          use case
      CreateTodo.java                       use case
      UpdateTodo.java                       use case: applies a partial patch
      DeleteTodo.java                       use case
    adapter/web/
      TodoController.java                   interface adapter: HTTP -> input DTO, JSON type checks
      TodoResponse.java                     presenter: output DTO -> JSON (snake_case keys)
      ErrorBody.java                        presenter: {"error": "..."}
      ApiExceptionHandler.java              interface adapter: exceptions -> 400/404
      BadRequestException.java              interface adapter: bad JSON shape, types, or path id
    adapter/persistence/
      InMemoryTodoRepository.java           interface adapter: implements TodoRepository with ConcurrentHashMap
      SqliteTodoRepository.java             interface adapter: implements TodoRepository with SQLite over JDBC
      RedisTodoRepository.java              interface adapter: implements TodoRepository with Redis via Jedis
      StorageException.java                 interface adapter: unchecked wrapper for driver errors (-> 500)
    config/
      TodosApplication.java                 frameworks & drivers: Spring Boot main
      UseCaseConfiguration.java             composition root: picks the repository from STORAGE, builds use cases
      UnknownStorageException.java          composition root: STORAGE is not memory/sqlite/redis
      UnknownStorageFailureAnalyzer.java    composition root: prints that error as a short startup failure
  src/test/java/com/example/todos/
    entity/TodoTest.java                    unit test: entity rules
    usecase/UpdateTodoTest.java             unit test: UpdateTodo with a fake repository
    adapter/persistence/
      TodoRepositoryContract.java           adapter tests: behavior shared by all three repositories
      InMemoryTodoRepositoryTest.java       runs the contract against the in-memory map
      SqliteTodoRepositoryTest.java         runs the contract on a temp file, plus a reopen test
      RedisTodoRepositoryTest.java          runs the contract on REDIS_URL; skipped if Redis is unreachable
```

## How the architecture is applied

- **Dependencies point inward.** `entity/Todo.java` imports only `java.time` and `java.util`. Classes in `usecase/` import `entity` and the JDK. `adapter/` imports `usecase` and `entity`. Nothing in `entity` or `usecase` imports `adapter`, `config`, Spring, or Jackson.
- **Entity holds the business rules.** `Todo` is a record whose compact constructor trims the title, rejects blank or over-200-character titles and over-2000-character descriptions, and defaults a null description to `""`. Every `Todo` instance has passed these checks, including ones built during updates. Length counts Unicode code points, so an emoji counts as one character.
- **One class per use case.** `ListTodos`, `GetTodo`, `CreateTodo`, `UpdateTodo`, `DeleteTodo` each expose `execute(...)`, take a plain input (a DTO or an id), and return `TodoOutput` or throw `ValidationException` / `TodoNotFoundException`. Java uses unchecked exceptions here where Go would return an error value; the adapter catches them in one place.
- **The use cases own the port.** `usecase/TodoRepository.java` is the interface. `InMemoryTodoRepository`, `SqliteTodoRepository`, and `RedisTodoRepository` in `adapter/persistence/` implement it. Use cases receive the interface through their constructors, so tests pass in a fake (see `UpdateTodoTest`).
- **Adapters translate.** `TodoController` reads the body as a Jackson `JsonNode`, checks that `title`/`description` are strings and `completed` is a boolean, and builds an input DTO. `TodoResponse` maps `TodoOutput` to JSON with `created_at` / `updated_at` keys. `ApiExceptionHandler` maps malformed JSON, `BadRequestException`, and `ValidationException` to 400 and `TodoNotFoundException` to 404.
- **Composition root.** `config/UseCaseConfiguration.java` is the only class that names a concrete repository and constructs the use cases. Spring calls its `@Bean` methods; the use case classes carry no annotations. `TodosApplication` lives in `config/`, so it sets `scanBasePackages = "com.example.todos"` to find the controller.
- **Time is injected.** Use cases take a `java.time.Clock`, which keeps tests deterministic without Spring.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Spring routes the request to `TodoController.update` (`adapter/web/TodoController.java`). Jackson parses the body into a `JsonNode`; invalid JSON raises `HttpMessageNotReadableException`, which `ApiExceptionHandler` turns into 400.
2. `parseId("1")` returns `1L`. A non-integer or non-positive id throws `BadRequestException` (400).
3. `optionalBoolean(body, "completed")` returns `true`. `title` and `description` are absent, so they stay `null`. A wrong type such as `"completed": "yes"` throws `BadRequestException` (400).
4. The controller calls `updateTodo.execute(new UpdateTodoInput(1, null, null, true))`.
5. `UpdateTodo` (`usecase/UpdateTodo.java`) loads the todo through the `TodoRepository` port, or throws `TodoNotFoundException` (404).
6. It builds a new `Todo` record, taking non-null fields from the input and the rest from the current todo, with `updatedAt = clock.instant()`. The record constructor re-validates title and description.
7. `repository.save(updated)` replaces the stored todo: a map entry in memory, an upsert row in SQLite, or a JSON value in Redis.
8. The use case returns `TodoOutput`; the controller maps it to `TodoResponse`, and Spring writes it as JSON with status 200.

## Storage backends

`config/UseCaseConfiguration.java`, method `todoRepository`, reads `STORAGE` and returns one of three `TodoRepository` implementations. Use cases receive the interface and never learn which one they got. Unknown values stop startup with `unknown STORAGE value '...'; expected memory, sqlite, or redis`.

| `STORAGE` | Class | Library | Settings |
|-----------|-------|---------|----------|
| `memory` (default) | `InMemoryTodoRepository` | JDK `ConcurrentHashMap` | none; data is lost on restart |
| `sqlite` | `SqliteTodoRepository` | `org.xerial:sqlite-jdbc` 3.47.1.0, plain JDBC via `DriverManager` | `SQLITE_PATH`, default `todos.db` in the working directory |
| `redis` | `RedisTodoRepository` | `redis.clients:jedis` 5.2.0 (`JedisPooled`) | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:java:clean:` |

Library versions come from the Spring Boot 3.4.1 BOM. No Spring JDBC or Spring Data starter is used, so Spring does not try to configure a `DataSource` when `STORAGE=memory`.

**SQLite.** On startup the adapter creates the `todos` table from [API.md](../../API.md) and a `todo_sequence` table holding one counter. The port reserves an id with `nextId()` before `save()`, so `nextId()` runs `UPDATE todo_sequence SET last_id = last_id + 1 ... RETURNING last_id`; the counter never goes down, so ids are not reused after a delete or a restart. `save()` is an `INSERT ... ON CONFLICT (id) DO UPDATE`. Row to entity: `completed` is stored as `0`/`1`, timestamps as `Instant.toString()` (RFC 3339, UTC), and rows are read back through the `Todo` constructor, which re-checks the title and description rules. The adapter holds one JDBC connection and its methods are `synchronized`, because a `Connection` is not safe for concurrent use.

**Redis.** Keys follow API.md: `INCR <prefix>next_id` allocates ids, `<prefix>todo:<id>` holds the todo as JSON with the API's field names, and `<prefix>ids` is a sorted set with score = id. `findAll()` reads `ZRANGE` then `MGET`. `save()` and `delete()` write the JSON key and the sorted set inside one `MULTI`/`EXEC`. The constructor sends `PING`, so a wrong `REDIS_URL` fails at startup.

**Errors.** `TodoRepository` methods declare no checked exceptions. Java's `SQLException` is checked, so the adapters wrap driver errors in the unchecked `StorageException`; Spring turns it into a 500. That kept the port unchanged: Java lets an unchecked exception cross an interface that doesn't mention it, where Go would need an `error` return added to every method.

**Files changed to add storage:** `pom.xml`, `.gitignore`, `application.properties` (bind address), `META-INF/spring.factories`, `config/UseCaseConfiguration.java`, and new files in `adapter/persistence/` and `config/`. Nothing in `entity/` or `usecase/` changed, including `TodoRepository.java`.

## Running locally

Prerequisites: JDK 21 and Maven. Verified with Temurin 21.0.13 and Maven 3.10.2. If Maven picks up a newer default JDK, point `JAVA_HOME` at 21 first.

```bash
brew install openjdk@21 maven
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
```

Run (from this directory):

```bash
mvn spring-boot:run                 # listens on 8901
PORT=9999 mvn spring-boot:run       # override the port
mvn test                            # unit + adapter tests (Redis tests skip if Redis is down)

STORAGE=sqlite mvn spring-boot:run                        # ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db mvn spring-boot:run

docker compose up -d                                      # from the repo root: Redis on 6380
STORAGE=redis mvn spring-boot:run                         # keys under todos:java:clean:
```

Or build the jar once and run it: `mvn -DskipTests package && STORAGE=sqlite java -jar target/todos-clean-0.0.1-SNAPSHOT.jar`.

Try it:

```bash
curl -s localhost:8901/todos
curl -s -X POST localhost:8901/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8901/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8901/todos/1
```

Smoke test against a freshly started server. SQLite and Redis keep data between runs, so reset first (stop the server before resetting SQLite):

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:java:clean:
../../smoke_test.sh http://localhost:8901
```
