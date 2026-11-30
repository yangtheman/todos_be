# Todo API in C++: Clean Architecture

A Todo REST API (see [../../API.md](../../API.md)) written in C++20. It depends only on the standard library, POSIX sockets, and the SQLite library that ships with the OS. The code is split into four layers: entities, use cases, interface adapters, and frameworks & drivers. Source files only include headers from their own layer or a layer further in. The HTTP server and JSON parser are hand-written on POSIX sockets to keep the build dependency-free. They are for learning, not production: in a real service, use [cpp-httplib](https://github.com/yhirose/cpp-httplib) or [Drogon](https://github.com/drogonframework/drogon) for HTTP and [nlohmann/json](https://github.com/nlohmann/json) for JSON. The Redis client is hand-written for the same reason; [hiredis](https://github.com/redis/hiredis) or [redis-plus-plus](https://github.com/sewenew/redis-plus-plus) would replace it. Only the outer two layers would change.

## Directory tree

```
clean/
  Makefile                               build, test, run (primary build)
  CMakeLists.txt                         alternative build for users with cmake
  .gitignore                             ignores build/ and todos.db*
  src/
    entities/
      todo.hpp                           entity: Todo struct, ValidationError, rule declarations
      todo.cpp                           entity: title/description validation (trim, length in UTF-8 characters)
    usecases/
      todo_repository.hpp                use case port: abstract TodoRepository
      dto.hpp                            use case boundary: CreateTodoInput, UpdateTodoInput, TodoOutput
      errors.hpp                         use case error: NotFoundError
      list_todos.hpp                     use case: ListTodos
      get_todo.hpp                       use case: GetTodo
      create_todo.hpp                    use case: CreateTodo
      update_todo.hpp                    use case: UpdateTodo (partial patch with std::optional)
      delete_todo.hpp                    use case: DeleteTodo
    adapters/
      http_types.hpp                     adapter: HttpRequest / HttpResponse structs the controller speaks
      todo_controller.hpp/.cpp           adapter (controller): routing, JSON -> DTO, errors -> status codes
      todo_presenter.hpp/.cpp            adapter (presenter): TodoOutput -> JSON, RFC 3339 timestamps
      json.hpp/.cpp                      adapter helper: flat-object JSON parser and string quoting
      in_memory_todo_repository.hpp/.cpp adapter (gateway): TodoRepository over std::map + std::mutex
      persistence/
        sqlite_todo_repository.hpp/.cpp  adapter (gateway): TodoRepository over SQLite (libsqlite3)
        redis_todo_repository.hpp/.cpp   adapter (gateway): TodoRepository over Redis
        resp_client.hpp/.cpp             adapter helper: minimal RESP2 Redis client on POSIX sockets, REDIS_URL parsing
        todo_record.hpp/.cpp             adapter helper: Todo <-> JSON, timestamp <-> RFC 3339 text
        storage_error.hpp                adapter error: StorageError (-> 500)
    frameworks/
      http_server.hpp/.cpp               framework & driver: HTTP/1.1 server on POSIX sockets, thread per connection
      main.cpp                           composition root: reads PORT and STORAGE, builds every object, starts the server
  tests/
    test_main.cpp                        plain-assert tests for entity rules and UpdateTodo
    persistence_test.cpp                 plain-assert tests for the SQLite and Redis adapters
```

## How the architecture is applied

**Dependency direction.** Every `#include` points inward:

- `entities/todo.hpp` includes only standard headers. It has no knowledge of HTTP, JSON, or storage.
- `usecases/*.hpp` include `entities/todo.hpp` and each other. No use case includes anything from `adapters/` or `frameworks/`.
- `adapters/*` include `usecases/` and `entities/`. `todo_controller.hpp` depends on `http_types.hpp` (adapter layer), not on the socket server, so the controller can be called from a test or another server without changes.
- `frameworks/http_server.hpp` includes `adapters/http_types.hpp`; the outer layer depends on the inner one, not the reverse.
- `frameworks/main.cpp` is the only file that names a concrete repository, every use case, and `TodoController` together.

**Entities.** `Todo` is a plain struct. The rules that hold for any todo (title trimmed, 1-200 characters; description at most 2000) live in `validated_title` and `validated_description` in `entities/todo.cpp`. Lengths are counted in Unicode code points, not bytes.

**Use cases own the port.** `usecases/todo_repository.hpp` declares `TodoRepository` as an abstract class with pure virtual functions (`= 0`). C++ has no `interface` keyword; a class with only pure virtual functions and a virtual destructor plays that role. Each use case holds a reference to the port, so it works with any implementation. `adapters/in_memory_todo_repository.cpp` implements it and is the only code that knows about `std::map` and `std::mutex`.

**One class per operation.** `ListTodos`, `GetTodo`, `CreateTodo`, `UpdateTodo`, `DeleteTodo` each expose one `execute` method. They take plain DTOs from `usecases/dto.hpp` and return `TodoOutput`, never the entity, so adapters cannot reach into entity internals.

**Errors.** Entities throw `ValidationError`; use cases throw `NotFoundError`; the JSON helper throws `json::ParseError` / `json::TypeError`. `TodoController::handle` in `adapters/todo_controller.cpp` is the single place that maps them to 400 and 404. Exceptions are the usual C++ error channel, and catching them in one spot keeps HTTP status codes out of the inner layers.

**Partial updates.** `UpdateTodoInput` uses `std::optional<std::string>` and `std::optional<bool>`. `std::nullopt` means "field not in the body", so `UpdateTodo::execute` only changes fields that are present.

## Storage backends

`STORAGE` picks the repository in `make_repository()` in `src/frameworks/main.cpp`. That function is the only code that names a concrete repository. Each adapter implements the same `TodoRepository` port from `usecases/todo_repository.hpp`, and the use cases hold a `TodoRepository&`, so they run unchanged against any of the three.

| `STORAGE` | Class | File | Library |
|-----------|-------|------|---------|
| `memory` (default) | `InMemoryTodoRepository` | `adapters/in_memory_todo_repository.cpp` | standard library |
| `sqlite` | `SqliteTodoRepository` | `adapters/persistence/sqlite_todo_repository.cpp` | SQLite C API (`libsqlite3`, from the OS) |
| `redis` | `RedisTodoRepository` | `adapters/persistence/redis_todo_repository.cpp` | hand-written RESP2 client in `adapters/persistence/resp_client.cpp` |

**SQLite.** The constructor opens `SQLITE_PATH` (default `todos.db`) and runs the `CREATE TABLE IF NOT EXISTS todos` statement from API.md. `Statement::todo()` maps one row to a `Todo`: `completed` is stored as 0/1, and timestamps as RFC 3339 text, parsed back by `parse_timestamp` in `todo_record.cpp`. `add` inserts without an id and reads `sqlite3_last_insert_rowid`; `AUTOINCREMENT` guarantees a deleted id is never handed out again, including after a restart. `update` and `remove` return `sqlite3_changes() > 0`, which is the "id was unknown" signal the port asks for. Every query is a prepared statement with bound parameters. Two RAII types free SQLite resources: `std::unique_ptr<sqlite3, Close>` for the connection and the `Statement` class for `sqlite3_stmt*`. Their destructors run during exception unwinding too, so an error never leaks a handle.

**Redis.** Keys follow API.md with the prefix from `REDIS_PREFIX` (default `todos:cpp:clean:`):

| Operation | Commands |
|-----------|----------|
| `add` | `INCR <prefix>next_id`, then `MULTI` / `SET <prefix>todo:<id> <json>` / `ZADD <prefix>ids <id> <id>` / `EXEC` |
| `find` | `GET <prefix>todo:<id>` |
| `list` | `ZRANGE <prefix>ids 0 -1`, then one `MGET` for all todo keys |
| `update` | `SET <prefix>todo:<id> <json> XX` (writes only if the key exists; a Nil reply means the id is unknown) |
| `remove` | `MULTI` / `DEL <prefix>todo:<id>` / `ZREM <prefix>ids <id>` / `EXEC` |

`todo_to_json` and `todo_from_json` in `todo_record.cpp` map a `Todo` to and from the same JSON shape as the API resource. `RespClient` keeps one connection, which the repository guards with a mutex because the server runs one thread per request. After an I/O error it drops the socket and reconnects on the next call.

**Errors.** Both adapters throw `StorageError` (`adapters/persistence/storage_error.hpp`) when the store fails. The controller does not catch it, so the catch-all in `frameworks/http_server.cpp` answers 500. C++ exceptions carry I/O failures through the existing port, so `TodoRepository` did not change.

**Files changed to add storage.** New: everything under `src/adapters/persistence/` and `tests/persistence_test.cpp`. Edited: `src/frameworks/main.cpp`, `Makefile`, `CMakeLists.txt`, `.gitignore`, this README. No file under `src/entities/` or `src/usecases/` changed.

## Walkthrough: `PATCH /todos/1 {"completed":true}`

1. **Frameworks & drivers.** `serve()` in `frameworks/http_server.cpp` accepts the connection and starts a thread. `handle_connection` reads headers until `\r\n\r\n`, reads `Content-Length` bytes of body, and builds an `HttpRequest{"PATCH", "/todos/1", "{\"completed\":true}"}`. It calls the handler that `main.cpp` passed in, a lambda that forwards to `TodoController::handle`.
2. **Interface adapter (controller).** `TodoController::handle` in `adapters/todo_controller.cpp` matches the `/todos/` prefix, parses `1` with `parse_id`, and parses the body with `json::parse_object`. `json::get_bool(body, "completed")` returns `std::optional<bool>{true}`; `title` and `description` are absent, so they stay `std::nullopt`. The controller builds `UpdateTodoInput{id=1, completed=true}` and calls `UpdateTodo::execute`.
3. **Use case.** `UpdateTodo::execute` in `usecases/update_todo.hpp` calls `repo_.find(1)` through the `TodoRepository` port. It sets `completed = true`, sets `updated_at` to now, and calls `repo_.update(todo)`. It returns `to_output(todo)`.
4. **Interface adapter (gateway).** `InMemoryTodoRepository::find` and `::update` in `adapters/in_memory_todo_repository.cpp` lock the mutex, look up id 1 in the `std::map`, and copy the todo in or out.
5. **Back out.** The controller passes the `TodoOutput` to `present_todo` in `adapters/todo_presenter.cpp`, which formats JSON with `std::format` and RFC 3339 timestamps. The controller returns `HttpResponse{200, json}`, and `write_response` sends it with `Content-Length` and `Connection: close`.

If the todo did not exist, step 3 throws `NotFoundError` and step 2's `catch` returns 404. If the body were `{"completed":"yes"}`, `json::get_bool` throws `TypeError` and the controller returns 400 without calling the use case.

## Running locally

**Prerequisites:** a C++20 compiler, `make`, and the SQLite library and header (`sqlite3.h`, linked with `-lsqlite3`). macOS ships both in the SDK; on Debian/Ubuntu install `libsqlite3-dev`. Verified with Apple clang 21 on macOS arm64; Linux builds are not verified. `python3` and `curl` are needed for the smoke test.

```bash
make            # builds build/todo_server with -Wall -Wextra -pedantic
make test       # builds and runs build/todo_tests and build/persistence_tests
make run        # starts the server on port 8501
PORT=9000 make run   # or: PORT=9000 ./build/todo_server
make clean
```

`build/persistence_tests` runs the Redis tests only when `REDIS_URL` (default `redis://localhost:6380`) answers. Otherwise it prints `skipping redis tests` and still passes.

Choosing storage:

```bash
STORAGE=sqlite ./build/todo_server                         # todos.db in the working directory
STORAGE=sqlite SQLITE_PATH=/tmp/todos.db ./build/todo_server
(cd ../.. && docker compose up -d)                         # Redis on localhost:6380
STORAGE=redis ./build/todo_server                          # keys under todos:cpp:clean:
STORAGE=redis REDIS_URL=redis://localhost:6380 REDIS_PREFIX=mytest: ./build/todo_server
```

An unknown `STORAGE` value, a database file that cannot be opened, or an unreachable Redis exits with status 1 and a message on stderr.

Reset persisted data before a smoke test (run from the repo root):

```bash
./reset_storage.sh sqlite cpp/clean/todos.db
./reset_storage.sh redis todos:cpp:clean:
```

CMake alternative (not verified here, since cmake was not available when this was written; it uses `find_package(SQLite3)`):

```bash
cmake -S . -B build-cmake && cmake --build build-cmake
./build-cmake/todo_server
ctest --test-dir build-cmake
```

Example requests:

```bash
curl -s localhost:8501/todos
curl -s -X POST localhost:8501/todos -H 'content-type: application/json' \
  -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8501/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:8501/todos/1
```

Smoke test (start a fresh server first):

```bash
./build/todo_server &
../../smoke_test.sh http://localhost:8501
kill %1
```

The server binds to `127.0.0.1` only, serves one request per connection, and does not support chunked request bodies or keep-alive.
