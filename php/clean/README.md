# Todo API: PHP, Clean Architecture

The Todo REST API from [API.md](../../API.md), written in PHP 8.4 with no dependencies and organized by Clean Architecture layers ([ARCHITECTURE.md](../../ARCHITECTURE.md)). It runs on PHP's built-in web server, loads classes with a small PSR-4 autoloader in `bootstrap.php` instead of Composer, and stores todos in one of three backends picked by `STORAGE`: a JSON file reset on each start (default), SQLite, or Redis. Default port: 9101, bound to 127.0.0.1.

## Directory tree

```
clean/
  bin/serve                                     driver: checks STORAGE, clears the store in memory mode, starts `php -S` on 127.0.0.1:$PORT (default 9101)
  bootstrap.php                                 driver: PSR-4 autoloader (Todos\ -> src/)
  public/index.php                              driver + composition root: picks the repository from STORAGE, wires concrete classes, runs one request
  src/Entity/Todo.php                           entity: Todo state + title/description rules
  src/Entity/ValidationError.php                entity: error for broken business rules
  src/UseCase/TodoRepository.php                use case: repository port (interface)
  src/UseCase/ListTodos.php                     use case: list all todos
  src/UseCase/GetTodo.php                       use case: fetch one todo
  src/UseCase/CreateTodo.php                    use case: create a todo
  src/UseCase/UpdateTodo.php                    use case: apply a partial update
  src/UseCase/DeleteTodo.php                    use case: delete a todo
  src/UseCase/CreateTodoInput.php               use case: input DTO for CreateTodo
  src/UseCase/UpdateTodoInput.php               use case: input DTO for UpdateTodo (null = field absent)
  src/UseCase/TodoOutput.php                    use case: output DTO returned by every use case
  src/UseCase/TodoNotFound.php                  use case: error when the id does not exist
  src/Adapter/Http/Request.php                  interface adapter: request value built from PHP superglobals
  src/Adapter/Http/Response.php                 interface adapter: status + JSON body, writes the HTTP response
  src/Adapter/Http/TodoController.php           interface adapter: routing, JSON -> input DTO, errors -> status codes
  src/Adapter/Http/TodoPresenter.php            interface adapter: output DTO -> JSON shape
  src/Adapter/Http/BadRequest.php               interface adapter: error for unparseable requests
  src/Adapter/Persistence/JsonFileTodoRepository.php  interface adapter: TodoRepository backed by var/todos.json (STORAGE=memory)
  src/Adapter/Persistence/SqliteTodoRepository.php    interface adapter: TodoRepository backed by SQLite via PDO (STORAGE=sqlite)
  src/Adapter/Persistence/RedisTodoRepository.php     interface adapter: TodoRepository backed by Redis (STORAGE=redis)
  src/Adapter/Persistence/RespClient.php              interface adapter: minimal Redis client (RESP2 over a TCP socket)
  tests/run.php                                 tests: entity rules, use cases with a fake repository, one contract run against each repository adapter
  composer.json                                 optional: same autoload mapping for Composer users
```

## How the architecture is applied

Dependencies point inward: `Adapter` imports `UseCase` and `Entity`, `UseCase` imports `Entity`, and `Entity` imports nothing from this project.

- **Entities.** `src/Entity/Todo.php` holds the fields and the rules: `validTitle()` trims and enforces 1-200 characters, `validDescription()` enforces at most 2000. Properties use PHP 8.4 asymmetric visibility (`public private(set)`), so other code can read them but only `create()` and `update()` change them. Timestamps are Unix seconds; the entity has no idea they become RFC 3339 strings.
- **Use cases.** One class per operation in `src/UseCase/`. Each takes a plain input (an `int` id or a readonly input DTO) and returns `TodoOutput` or throws `TodoNotFound`/`ValidationError`. None of them return the entity, so callers cannot mutate it outside a use case.
- **Port.** `src/UseCase/TodoRepository.php` is an interface owned by the use-case layer. Use cases depend on it, not on any storage class. `tests/run.php` passes an anonymous class that implements it with a plain array.
- **Adapters.** `TodoController` is the only code that sees JSON. It checks types (`is_string`, `is_bool`), uses `array_key_exists` to tell an absent PATCH field from a present one, builds the input DTO, and maps `BadRequest` and `ValidationError` to 400 and `TodoNotFound` to 404. `TodoPresenter` formats timestamps with `gmdate('Y-m-d\TH:i:s\Z')`. `JsonFileTodoRepository`, `SqliteTodoRepository`, and `RedisTodoRepository` implement the port.
- **Composition root.** `public/index.php` is the only file that names every concrete class and the only one that reads `STORAGE`. Swapping the HTTP adapter for Slim, Laravel, or Symfony in production would replace `Request`, `Response`, and the routing in `TodoController`; the use cases and entity stay as they are.

### Why storage is a JSON file

The API spec calls for an in-memory store. PHP uses a shared-nothing model: every request starts with empty memory and everything is discarded when the request ends. A PHP array would be empty on every request. `JsonFileTodoRepository` keeps `{"last_id", "todos"}` in `var/todos.json` and holds a `flock` lock for each read (shared) or write (exclusive). `bin/serve` deletes the file before starting the server, which gives the same "empty on restart" behavior as the other languages. Each repository method takes its own lock, so a use case's read-then-write is not atomic across concurrent requests; `php -S` runs one request at a time unless `PHP_CLI_SERVER_WORKERS` is set.

SQLite and Redis suit this request model better than the JSON file: each request opens a connection, and the database handles locking and keeps state between requests.

## Storage backends

`todoRepository()` in `public/index.php` reads `STORAGE` and returns one of three `TodoRepository` implementations. `bin/serve` rejects any other value before starting the server. Nothing else knows which store is active.

| `STORAGE` | Class | Library | Config |
|---|---|---|---|
| `memory` (default) | `JsonFileTodoRepository` | none (`flock` + `json_encode`) | `var/todos.json`, deleted by `bin/serve` |
| `sqlite` | `SqliteTodoRepository` | PDO with the bundled `pdo_sqlite` driver | `SQLITE_PATH`, default `todos.db` in this directory |
| `redis` | `RedisTodoRepository` | `RespClient`, written here over `stream_socket_client` | `REDIS_URL` (default `redis://localhost:6380`), `REDIS_PREFIX` (default `todos:php:clean:`) |

**SQLite.** The `todos` table matches API.md. The adapter creates it on connect. `toEntity()` turns a row into a `Todo`: `completed` 0/1 becomes `bool`, and the RFC 3339 `created_at`/`updated_at` strings become Unix seconds; `save()` does the reverse and writes with `INSERT ... ON CONFLICT (id) DO UPDATE`. The port allocates an id before the row exists (`nextId()` then `save()`), so the adapter adds a one-column `todo_ids` table with `AUTOINCREMENT`: `nextId()` inserts a row, reads `lastInsertId()`, and deletes the row. SQLite's `sqlite_sequence` keeps the highest value, so an id is never handed out twice, even after a delete or a restart.

**Redis.** Keys follow API.md. `nextId()` is `INCR <prefix>next_id`. `save()` writes `<prefix>todo:<id>` as JSON in the API resource shape and adds the id to the `<prefix>ids` sorted set (score = id), both inside `MULTI`/`EXEC`. `findAll()` reads ids with `ZRANGE` and the todos with one `MGET`. `delete()` removes the key and the set member in one transaction. `fromJson()` maps the JSON back to a `Todo`.

`RespClient` is under 200 lines of RESP2 (write commands, parse `+ - : $ *` replies, `MULTI`/`EXEC`, optional `AUTH` and `SELECT` from the URL). It exists so the project keeps zero dependencies. In production, use the phpredis extension or Predis instead; only `RedisTodoRepository` and `public/index.php` would change.

Files changed to add storage:

- added: `src/Adapter/Persistence/SqliteTodoRepository.php`, `RedisTodoRepository.php`, `RespClient.php`
- changed: `public/index.php` (choose the repository), `bin/serve` (validate `STORAGE`, reset only in memory mode), `tests/run.php`, `.gitignore`
- unchanged: everything in `src/Entity/` and `src/UseCase/`, including the `TodoRepository` port. No interface change was needed: PHP exceptions are unchecked, so a `PDOException` or a Redis socket error propagates from any port method without the signature saying so, and `public/index.php` turns it into a 500.

## One request: `PATCH /todos/1 {"completed": true}`

1. `php -S` runs `public/index.php` for every request. It loads `bootstrap.php`, builds the repository named by `STORAGE` (here the default, `JsonFileTodoRepository`), the five use cases, and `TodoController`.
2. `Request::fromGlobals()` (`src/Adapter/Http/Request.php`) reads `REQUEST_METHOD`, the path from `parse_url(REQUEST_URI)`, and the body from `php://input`.
3. `TodoController::route()` matches `/todos/1`, checks the id against `/^[1-9]\d*$/` (so `abc`, `0`, and `-1` are 400), and calls `update()`.
4. `decodeObject()` runs `json_decode(..., JSON_THROW_ON_ERROR)`; a `JsonException` or a non-object body becomes `BadRequest` (400). `completed` passes `is_bool`; `title` and `description` are absent, so they are `null` in `UpdateTodoInput(1, null, null, true)`.
5. `UpdateTodo::execute()` (`src/UseCase/UpdateTodo.php`) loads the entity through the port. A missing id throws `TodoNotFound` (404).
6. `Todo::update()` (`src/Entity/Todo.php`) skips null fields, sets `completed = true`, and sets `updatedAt`.
7. `UpdateTodo` calls `save()`. `JsonFileTodoRepository` locks `var/todos.json` exclusively, rewrites the row, and unlocks.
8. `UpdateTodo` returns `TodoOutput`; `TodoPresenter::present()` turns it into the JSON array; `Response::send()` writes status 200 and the body.

## Run locally

Prerequisite: PHP 8.4 with `mbstring` (included in Homebrew's build).

```bash
brew install php
cd php/clean
bin/serve                    # http://localhost:9101, empty store
PORT=9200 bin/serve          # another port
php tests/run.php            # unit + adapter tests, no PHPUnit needed; Redis tests skip if Redis is down
```

Use `bin/serve` rather than calling `php -S` directly; it validates `STORAGE`, resolves `SQLITE_PATH`, and clears the store in memory mode.

Persistent backends keep data across restarts:

```bash
STORAGE=sqlite bin/serve                          # php/clean/todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/todos.db bin/serve

docker compose up -d                              # from the repo root: Redis on localhost:6380
STORAGE=redis bin/serve                           # keys under todos:php:clean:
```

Reset them before running the smoke test (from the repo root):

```bash
./reset_storage.sh sqlite php/clean/todos.db
./reset_storage.sh redis todos:php:clean:
```

```bash
curl -s localhost:9101/todos
curl -s -X POST localhost:9101/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:9101/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:9101/todos/1
```

Smoke test against a freshly started server:

```bash
../../smoke_test.sh http://localhost:9101
```
