# Todo API: PHP, Domain-Driven Design

The Todo REST API from [API.md](../../API.md), written in PHP 8.4 with no dependencies and organized around one bounded context, `Todo`, using tactical DDD patterns ([ARCHITECTURE.md](../../ARCHITECTURE.md)). The `Todo` aggregate and its value objects hold every rule, an application service coordinates load, behavior, save, and event publishing, and infrastructure supplies HTTP, storage, and an event logger. It runs on PHP's built-in web server with a small PSR-4 autoloader in `bootstrap.php` instead of Composer, and stores todos in one of three backends picked by `STORAGE`: a JSON file reset on each start (default), SQLite, or Redis. Default port: 9102, bound to 127.0.0.1.

## Directory tree

```
ddd/
  bin/serve                                           driver: checks STORAGE, clears the store in memory mode, starts `php -S` on 127.0.0.1:$PORT (default 9102)
  bootstrap.php                                       driver: PSR-4 autoloader (Todos\ -> src/)
  public/index.php                                    driver: router script, picks the repository from STORAGE, wires infrastructure to the application service
  src/Todo/                                           bounded context
    Domain/Todo.php                                   aggregate root: create, rename, changeDescription, complete, reopen, delete
    Domain/TodoId.php                                 value object: positive integer id
    Domain/Title.php                                  value object: trimmed, 1-200 characters
    Domain/Description.php                            value object: 0-2000 characters
    Domain/DomainEvent.php                            domain event marker interface
    Domain/TodoCreated.php                            domain event
    Domain/TodoRenamed.php                            domain event
    Domain/TodoCompleted.php                          domain event
    Domain/TodoReopened.php                           domain event
    Domain/TodoDeleted.php                            domain event
    Domain/InvalidTodo.php                            domain error: a rule was broken
    Domain/TodoNotFound.php                           domain error: no aggregate with that id
    Domain/TodoRepository.php                         repository interface (whole aggregates)
    Application/TodoApplicationService.php            application service: load, call behavior, save, publish
    Application/EventPublisher.php                    port the application service publishes through
    Infrastructure/Persistence/JsonFileTodoRepository.php  repository backed by var/todos.json (STORAGE=memory)
    Infrastructure/Persistence/SqliteTodoRepository.php    repository backed by SQLite via PDO (STORAGE=sqlite)
    Infrastructure/Persistence/RedisTodoRepository.php     repository backed by Redis (STORAGE=redis)
    Infrastructure/Persistence/RespClient.php              minimal Redis client (RESP2 over a TCP socket)
    Infrastructure/LoggingEventPublisher.php          EventPublisher that writes events to the server log
    Infrastructure/Http/Request.php                   HTTP interface: request value built from PHP superglobals
    Infrastructure/Http/Response.php                  HTTP interface: status + JSON body, writes the HTTP response
    Infrastructure/Http/TodoController.php            HTTP interface: routing, JSON parsing, aggregate -> JSON
    Infrastructure/Http/BadRequest.php                HTTP interface: error for unparseable requests
  tests/run.php                                       tests: value objects, aggregate events, application service, one contract run against each repository
  composer.json                                       optional: same autoload mapping for Composer users
```

## How the architecture is applied

- **Bounded context.** Everything lives under `src/Todo/` (namespace `Todos\Todo`), split into `Domain`, `Application`, and `Infrastructure`. A second context would be a sibling directory with its own three layers.
- **Value objects.** `Title`, `Description`, and `TodoId` are `final readonly` classes that validate in the constructor and throw `InvalidTodo`. A `Title` object that exists is always trimmed and 1-200 characters, so nothing downstream checks it again.
- **Aggregate root.** `Domain/Todo.php` has a private constructor, two named constructors (`create()` records `TodoCreated`; `reconstitute()` is for the repository and records nothing), and behavior methods named in the ubiquitous language. Properties are `public private(set)` (PHP 8.4 asymmetric visibility): readable everywhere, writable only inside the class, so there are no setters. `complete()` on a completed todo and `reopen()` on an open one are no-ops and record nothing.
- **Domain events.** Each behavior appends an event to a private list. `pullEvents()` returns and clears it. Events carry plain ints and strings so they serialize without conversion.
- **Repository.** `Domain/TodoRepository.php` is defined in the domain and works on whole aggregates: `nextId`, `findById`, `findAll`, `save`, `delete`. Three infrastructure classes implement it (see [Storage backends](#storage-backends)); each rebuilds aggregates with `Todo::reconstitute()`, so loading records no events.
- **Application service.** `TodoApplicationService` has no rules of its own. It turns a PATCH into domain verbs (`title` -> `rename()`, `completed: true` -> `complete()`, `completed: false` -> `reopen()`), builds all value objects before changing anything so a bad field leaves the aggregate untouched, saves, then publishes events through `EventPublisher`. In `createTodo()` the value objects are built before `nextId()`, so a rejected request does not use up an id.
- **Infrastructure.** `TodoController` checks JSON types (`is_string`, `is_bool`), uses `array_key_exists` to tell an absent PATCH field from a present one, maps `BadRequest` and `InvalidTodo` to 400 and `TodoNotFound` to 404, and serializes the aggregate with `gmdate('Y-m-d\TH:i:s\Z')`. In production, Slim, Laravel, or Symfony would replace `Request`, `Response`, and the routing in `TodoController`; domain and application code would not change. `LoggingEventPublisher` writes lines like `event TodoCompleted {"todoId":1,"occurredAt":...}` to stderr, where a message broker would go in a real system.

### Why storage is a JSON file

The API spec calls for an in-memory store. PHP uses a shared-nothing model: every request starts with empty memory and everything is discarded when the request ends. A PHP array would be empty on every request. `JsonFileTodoRepository` keeps `{"last_id", "todos"}` in `var/todos.json` and holds a `flock` lock for each read (shared) or write (exclusive). `bin/serve` deletes the file before starting the server, which gives the same "empty on restart" behavior as the other languages. Each repository method takes its own lock, so load-then-save is not atomic across concurrent requests; `php -S` runs one request at a time unless `PHP_CLI_SERVER_WORKERS` is set.

SQLite and Redis suit this request model better than the JSON file: each request opens a connection, and the database handles locking and keeps state between requests.

## Storage backends

`todoRepository()` in `public/index.php` reads `STORAGE` and returns one of three `TodoRepository` implementations. `bin/serve` rejects any other value before starting the server. The domain and application layers do not know which store is active.

| `STORAGE` | Class | Library | Config |
|---|---|---|---|
| `memory` (default) | `JsonFileTodoRepository` | none (`flock` + `json_encode`) | `var/todos.json`, deleted by `bin/serve` |
| `sqlite` | `SqliteTodoRepository` | PDO with the bundled `pdo_sqlite` driver | `SQLITE_PATH`, default `todos.db` in this directory |
| `redis` | `RedisTodoRepository` | `RespClient`, written here over `stream_socket_client` | `REDIS_URL` (default `redis://localhost:6380`), `REDIS_PREFIX` (default `todos:php:ddd:`) |

**SQLite.** The `todos` table matches API.md. The adapter creates it on connect. `toAggregate()` turns a row into value objects (`TodoId`, `Title`, `Description`) and calls `Todo::reconstitute()`: `completed` 0/1 becomes `bool`, and the RFC 3339 `created_at`/`updated_at` strings become Unix seconds. `save()` reads the aggregate's public properties and writes with `INSERT ... ON CONFLICT (id) DO UPDATE`. The domain allocates an id before the row exists (`nextId()` then `save()`), so the adapter adds a one-column `todo_ids` table with `AUTOINCREMENT`: `nextId()` inserts a row, reads `lastInsertId()`, and deletes the row. SQLite's `sqlite_sequence` keeps the highest value, so an id is never handed out twice, even after a delete or a restart.

**Redis.** Keys follow API.md. `nextId()` is `INCR <prefix>next_id`. `save()` writes `<prefix>todo:<id>` as JSON in the API resource shape and adds the id to the `<prefix>ids` sorted set (score = id), both inside `MULTI`/`EXEC`. `findAll()` reads ids with `ZRANGE` and the aggregates with one `MGET`. `delete()` removes the key and the set member in one transaction. `fromJson()` rebuilds the aggregate through `Todo::reconstitute()`.

`RespClient` is under 200 lines of RESP2 (write commands, parse `+ - : $ *` replies, `MULTI`/`EXEC`, optional `AUTH` and `SELECT` from the URL). It exists so the project keeps zero dependencies. In production, use the phpredis extension or Predis instead; only `RedisTodoRepository` and `public/index.php` would change.

Files changed to add storage:

- added: `src/Todo/Infrastructure/Persistence/SqliteTodoRepository.php`, `RedisTodoRepository.php`, `RespClient.php`
- changed: `public/index.php` (choose the repository), `bin/serve` (validate `STORAGE`, reset only in memory mode), `tests/run.php`, `.gitignore`
- unchanged: everything in `src/Todo/Domain/` and `src/Todo/Application/`, including the `TodoRepository` interface. No interface change was needed: PHP exceptions are unchecked, so a `PDOException` or a Redis socket error propagates from any repository method without the signature saying so, and `public/index.php` turns it into a 500. Because `save()` runs before `publish()`, a failed write publishes no events.

## One request: `PATCH /todos/1 {"completed": true}`

1. `php -S` runs `public/index.php`. It loads `bootstrap.php` and builds the repository named by `STORAGE` (here the default, `JsonFileTodoRepository`), `LoggingEventPublisher`, `TodoApplicationService`, and `TodoController`.
2. `Request::fromGlobals()` reads the method, the path from `parse_url(REQUEST_URI)`, and the body from `php://input`.
3. `TodoController::route()` matches `/todos/1`, checks the id against `/^[1-9]\d*$/` (so `abc`, `0`, and `-1` are 400), and calls `update()`.
4. `decodeObject()` runs `json_decode(..., JSON_THROW_ON_ERROR)` and requires an object. `completed` passes `is_bool`; absent `title` and `description` become `null`. It calls `updateTodo(1, null, null, true)`.
5. `TodoApplicationService::updateTodo()` builds `TodoId(1)` and loads the aggregate from the repository, or throws `TodoNotFound` (404).
6. `completed === true` becomes `$todo->complete($now)`. The aggregate sets `completed`, bumps `updatedAt`, and records `TodoCompleted`.
7. The service calls `save()`. `JsonFileTodoRepository` locks `var/todos.json` exclusively, rewrites the row, and unlocks.
8. After the save succeeds, the service drains `pullEvents()` and passes `TodoCompleted` to `LoggingEventPublisher`, which writes it to the server log.
9. `TodoController::present()` serializes the aggregate; `Response::send()` writes status 200 and the JSON body.

## Run locally

Prerequisite: PHP 8.4 with `mbstring` (included in Homebrew's build).

```bash
brew install php
cd php/ddd
bin/serve                    # http://localhost:9102, empty store
PORT=9200 bin/serve          # another port
php tests/run.php            # unit + adapter tests, no PHPUnit needed; Redis tests skip if Redis is down
```

Use `bin/serve` rather than calling `php -S` directly; it validates `STORAGE`, resolves `SQLITE_PATH`, and clears the store in memory mode. Domain events appear in the server's terminal output.

Persistent backends keep data across restarts:

```bash
STORAGE=sqlite bin/serve                          # php/ddd/todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/todos.db bin/serve

docker compose up -d                              # from the repo root: Redis on localhost:6380
STORAGE=redis bin/serve                           # keys under todos:php:ddd:
```

Reset them before running the smoke test (from the repo root):

```bash
./reset_storage.sh sqlite php/ddd/todos.db
./reset_storage.sh redis todos:php:ddd:
```

```bash
curl -s localhost:9102/todos
curl -s -X POST localhost:9102/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:9102/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:9102/todos/1
```

Smoke test against a freshly started server:

```bash
../../smoke_test.sh http://localhost:9102
```
