# Todo API in C++: Domain-Driven Design

A Todo REST API (see [../../API.md](../../API.md)) written in C++20. It depends only on the standard library, POSIX sockets, and the SQLite library that ships with the OS. The code models one bounded context, `todo`, with tactical DDD patterns: a `Todo` aggregate root, self-validating value objects, domain events, a repository interface owned by the domain, and an application service that loads, changes, saves, and publishes. The HTTP server and JSON parser are hand-written on POSIX sockets to keep the build dependency-free. They are for learning, not production: in a real service, use [cpp-httplib](https://github.com/yhirose/cpp-httplib) or [Drogon](https://github.com/drogonframework/drogon) for HTTP and [nlohmann/json](https://github.com/nlohmann/json) for JSON. Only `infrastructure/http/` would change. The Redis client in `infrastructure/persistence/` is hand-written for the same reason; [hiredis](https://github.com/redis/hiredis) or [redis-plus-plus](https://github.com/sewenew/redis-plus-plus) would replace it.

## Directory tree

```
ddd/
  Makefile                                   build, test, run (primary build)
  CMakeLists.txt                             alternative build for users with cmake
  .gitignore                                 ignores build/ and todos.db*
  src/
    main.cpp                                 entry point: reads PORT and STORAGE, wires infrastructure into the service, starts the server
    todo/                                    bounded context
      domain/
        todo.hpp/.cpp                        aggregate root: Todo with create, reconstitute, rename, change_description, complete, reopen, mark_deleted
        value_objects.hpp/.cpp               value objects: TodoId, Title, Description (validated in constructors)
        events.hpp                           domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
        errors.hpp                           domain errors: DomainError (-> 400), TodoNotFound (-> 404)
        todo_repository.hpp                  repository interface: next_id, find_by_id, find_all, save, remove
      application/
        todo_application_service.hpp/.cpp    application service and commands: load, call domain verbs, save, publish
        event_publisher.hpp                  port: abstract EventPublisher
      infrastructure/
        in_memory_todo_repository.hpp/.cpp   repository implementation: std::map + std::mutex
        logging_event_publisher.hpp/.cpp     EventPublisher implementation: one stdout line per event
        persistence/
          sqlite_todo_repository.hpp/.cpp    repository implementation: SQLite (libsqlite3)
          redis_todo_repository.hpp/.cpp     repository implementation: Redis
          resp_client.hpp/.cpp               minimal RESP2 Redis client on POSIX sockets, REDIS_URL parsing
          todo_record.hpp/.cpp               aggregate <-> JSON, timestamp <-> RFC 3339 text, row -> aggregate
          storage_error.hpp                  StorageError (-> 500)
        http/
          todo_http_handler.hpp/.cpp         HTTP interface: routing, JSON -> commands, aggregate -> JSON, errors -> status
          json.hpp/.cpp                      flat-object JSON parser and string quoting
          http_server.hpp/.cpp               HTTP/1.1 server on POSIX sockets, thread per connection
  tests/
    test_main.cpp                            plain-assert tests for value objects, the aggregate, and the application service
    persistence_test.cpp                     plain-assert tests for the SQLite and Redis repositories
```

## How the architecture is applied

**Aggregate root.** `Todo` in `domain/todo.hpp` has private fields and a private constructor. The only ways to get one are `Todo::create(...)` for a new todo, `Todo::reconstitute(...)` for one loaded from storage, or copying an existing one. The only ways to change one are the verbs `rename`, `change_description`, `complete`, `reopen`, and `mark_deleted`. There are no setters, so every state change goes through code that can enforce rules and record events. The verbs are idempotent: completing a completed todo records nothing and leaves `updated_at` unchanged.

**Value objects.** `Title`, `Description`, and `TodoId` in `domain/value_objects.hpp` validate in their constructors and throw `DomainError` on bad input. `Title` trims and rejects blank or >200-character text, counted in Unicode code points. Because the aggregate's methods take a `Title` rather than a `std::string`, an invalid title cannot reach the aggregate. They have no setters and compare by value (`operator==` / `operator<=>` defaulted).

**Domain events.** `domain/events.hpp` defines one struct per event and a `DomainEvent` `std::variant` that holds any one of them. `std::variant` is C++'s type-safe tagged union; `std::visit` dispatches on whichever type it holds, as `infrastructure/logging_event_publisher.cpp` does. The aggregate appends to `events_` inside each verb. The application service calls `pull_events()` (which returns and clears the list) before saving, then publishes after the save succeeds. Pulling first keeps the stored copy free of events that were already published. `change_description` records no event because the context's event list (TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted) has none for it.

**Repository.** `domain/todo_repository.hpp` is an abstract class (pure virtual functions) that lives in the domain and works in whole aggregates. `next_id()` hands out ids before an aggregate exists, so `Todo::create` can record `TodoCreated` with the real id. `infrastructure/in_memory_todo_repository.cpp` implements it with a counter that only grows, so deleted ids are never reused.

**Application service.** `TodoApplicationService` in `application/todo_application_service.cpp` holds no business rules. For each command it builds value objects from raw strings, loads the aggregate, calls domain verbs, saves, and publishes. It translates the PATCH shape into domain language: `completed: true` calls `todo.complete()`, `completed: false` calls `todo.reopen()`, a `title` calls `todo.rename(Title(...))`. It builds every value object before loading the aggregate, so one invalid field rejects the whole request. A `std::mutex` serializes load-modify-save so a concurrent DELETE cannot be undone by a PATCH saving a stale copy. A database would use a transaction instead.

**Infrastructure.** `infrastructure/` depends on `domain/` and `application/`; neither of those includes anything from `infrastructure/`. `main.cpp` is the only file that names the concrete repository, publisher, and handler.

## Storage backends

`STORAGE` picks the repository in `make_repository()` in `src/main.cpp`. That function is the only code that names a concrete repository. All three implement `domain::TodoRepository`, and `TodoApplicationService` holds a `TodoRepository&`, so the domain and application layers run unchanged against any of them.

| `STORAGE` | Class | File | Library |
|-----------|-------|------|---------|
| `memory` (default) | `InMemoryTodoRepository` | `infrastructure/in_memory_todo_repository.cpp` | standard library |
| `sqlite` | `SqliteTodoRepository` | `infrastructure/persistence/sqlite_todo_repository.cpp` | SQLite C API (`libsqlite3`, from the OS) |
| `redis` | `RedisTodoRepository` | `infrastructure/persistence/redis_todo_repository.cpp` | hand-written RESP2 client in `infrastructure/persistence/resp_client.cpp` |

**SQLite.** The constructor opens `SQLITE_PATH` (default `todos.db`) and creates the `todos` table from API.md. The domain asks for an id before the aggregate exists (`next_id()`), so the adapter adds one table, `todo_ids (id INTEGER PRIMARY KEY AUTOINCREMENT)`: `next_id` inserts a row, reads `sqlite3_last_insert_rowid`, and deletes the row. `AUTOINCREMENT` keeps the counter in `sqlite_sequence`, so an id is never handed out twice, including after a restart. `save` is an upsert (`INSERT ... ON CONFLICT(id) DO UPDATE`) with the id from the aggregate. `Statement::todo()` maps a row back through `restore_todo` in `todo_record.cpp`, which builds `TodoId`, `Title`, and `Description` and calls `Todo::reconstitute`. `completed` is stored as 0/1, timestamps as RFC 3339 text. Every query is a prepared statement with bound parameters. Two RAII types free SQLite resources: `std::unique_ptr<sqlite3, Close>` for the connection and the `Statement` class for `sqlite3_stmt*`. Their destructors also run when an exception unwinds, so an error never leaks a handle.

**Redis.** Keys follow API.md with the prefix from `REDIS_PREFIX` (default `todos:cpp:ddd:`):

| Operation | Commands |
|-----------|----------|
| `next_id` | `INCR <prefix>next_id` |
| `find_by_id` | `GET <prefix>todo:<id>` |
| `find_all` | `ZRANGE <prefix>ids 0 -1`, then one `MGET` for all todo keys |
| `save` | `MULTI` / `SET <prefix>todo:<id> <json>` / `ZADD <prefix>ids <id> <id>` / `EXEC` |
| `remove` | `MULTI` / `DEL <prefix>todo:<id>` / `ZREM <prefix>ids <id>` / `EXEC` |

`todo_to_json` and `todo_from_json` in `todo_record.cpp` map the aggregate to and from the same JSON shape as the API resource. `RespClient` keeps one connection, which the repository guards with a mutex because the server runs one thread per request. After an I/O error it drops the socket and reconnects on the next call.

**Errors.** Both repositories throw `StorageError` (`infrastructure/persistence/storage_error.hpp`) when the store fails. If stored data breaks a value-object rule, `restore_todo` turns the `DomainError` into `StorageError`, so bad data in the store is a 500, not a 400 blamed on the client. The HTTP handler does not catch `StorageError`; the catch-all in `infrastructure/http/http_server.cpp` answers 500. The repository interface did not change: C++ exceptions already carry I/O failures through `void` and `std::optional` returns.

**Domain change: `Todo::reconstitute`.** The aggregate's constructor is private and `Todo::create` stamps `now()` and records `TodoCreated`. The in-memory repository never needed anything else because it stores whole C++ objects. A database stores fields, so loading needs a way to rebuild a `Todo` with its saved `completed` flag and timestamps. `Todo::reconstitute(id, title, description, completed, created_at, updated_at)` in `domain/todo.hpp` and `domain/todo.cpp` does that and records no events, since loading is not a domain change. It still takes value objects, so the domain rules apply to stored data too. This is the only edit to a domain or application file.

**Files changed to add storage.** New: everything under `src/todo/infrastructure/persistence/` and `tests/persistence_test.cpp`. Edited: `src/main.cpp`, `src/todo/domain/todo.hpp` and `todo.cpp` (`reconstitute` only, explained above), `Makefile`, `CMakeLists.txt`, `.gitignore`, this README. No file under `src/todo/application/` changed.

## Walkthrough: `PATCH /todos/1 {"completed":true}`

1. **HTTP server.** `serve()` in `infrastructure/http/http_server.cpp` accepts the connection and starts a thread. `handle_connection` reads headers, reads `Content-Length` bytes of body, and builds `HttpRequest{"PATCH", "/todos/1", "{\"completed\":true}"}`. It calls the handler from `main.cpp`, which forwards to `TodoHttpHandler::handle`.
2. **HTTP interface.** `TodoHttpHandler::handle` in `infrastructure/http/todo_http_handler.cpp` matches `/todos/`, parses id `1`, and parses the body with `json::parse_object`. `json::get_bool` returns `std::optional<bool>{true}`; absent fields stay `std::nullopt`. It builds `UpdateTodoCommand{id=1, completed=true}` and calls `service_.update_todo(cmd)`.
3. **Application service.** `update_todo` constructs `TodoId(1)`, locks `write_mu_`, and calls `load`, which calls `repo_.find_by_id`. Because `cmd.completed` is `true`, it calls `todo.complete()`.
4. **Aggregate.** `Todo::complete` in `domain/todo.cpp` sees `completed_ == false`, sets it to `true`, appends `TodoCompleted{id}` to `events_`, and updates `updated_at_`.
5. **Repository.** The service pulls the events, then calls `repo_.save(todo)`. `InMemoryTodoRepository::save` locks its mutex and replaces entry 1 in the `std::map`.
6. **Events.** The service calls `publisher_.publish(events)`. `LoggingEventPublisher` prints `event: TodoCompleted id=1`.
7. **Back out.** The service returns the aggregate. The handler serializes it with `to_json` (RFC 3339 timestamps via `std::format`) and returns `HttpResponse{200, json}`. The server writes it with `Content-Length` and `Connection: close`.

If id 1 does not exist, `load` throws `TodoNotFound` and the handler returns 404. If the body is `{"title":""}`, the `Title` constructor throws `DomainError` before the aggregate is loaded, and the handler returns 400.

## Running locally

**Prerequisites:** a C++20 compiler, `make`, and the SQLite library and header (`sqlite3.h`, linked with `-lsqlite3`). macOS ships both in the SDK; on Debian/Ubuntu install `libsqlite3-dev`. Verified with Apple clang 21 on macOS arm64; Linux builds are not verified. `python3` and `curl` are needed for the smoke test.

```bash
make            # builds build/todo_server with -Wall -Wextra -pedantic
make test       # builds and runs build/todo_tests and build/persistence_tests
make run        # starts the server on port 8502
PORT=9000 make run   # or: PORT=9000 ./build/todo_server
make clean
```

`build/persistence_tests` runs the Redis tests only when `REDIS_URL` (default `redis://localhost:6380`) answers. Otherwise it prints `skipping redis tests` and still passes.

Choosing storage:

```bash
STORAGE=sqlite ./build/todo_server                         # todos.db in the working directory
STORAGE=sqlite SQLITE_PATH=/tmp/todos.db ./build/todo_server
(cd ../.. && docker compose up -d)                         # Redis on localhost:6380
STORAGE=redis ./build/todo_server                          # keys under todos:cpp:ddd:
STORAGE=redis REDIS_URL=redis://localhost:6380 REDIS_PREFIX=mytest: ./build/todo_server
```

An unknown `STORAGE` value, a database file that cannot be opened, or an unreachable Redis exits with status 1 and a message on stderr.

Reset persisted data before a smoke test (run from the repo root):

```bash
./reset_storage.sh sqlite cpp/ddd/todos.db
./reset_storage.sh redis todos:cpp:ddd:
```

CMake alternative (not verified here, since cmake was not available when this was written; it uses `find_package(SQLite3)`):

```bash
cmake -S . -B build-cmake && cmake --build build-cmake
./build-cmake/todo_server
ctest --test-dir build-cmake
```

Example requests:

```bash
curl -s localhost:8502/todos
curl -s -X POST localhost:8502/todos -H 'content-type: application/json' \
  -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8502/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:8502/todos/1
```

Domain events appear on the server's stdout, for example `event: TodoCompleted id=1`.

Smoke test (start a fresh server first):

```bash
./build/todo_server &
../../smoke_test.sh http://localhost:8502
kill %1
```

The server binds to `127.0.0.1` only, serves one request per connection, and does not support chunked request bodies or keep-alive.
