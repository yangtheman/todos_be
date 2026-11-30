# Todo API in Elixir: Domain-Driven Design

This is the Todo REST API from [API.md](../../API.md), written in Elixir with Plug, Bandit, and Jason, and organized around one bounded context, `todo`, using tactical DDD patterns (see [ARCHITECTURE.md](../../ARCHITECTURE.md)). The `Todo` aggregate changes state only through domain verbs (`create`, `rename`, `change_description`, `complete`, `reopen`, `delete`) and records domain events. Value objects (`TodoId`, `Title`, `Description`) validate themselves when constructed. `TodoApplicationService` loads aggregates, calls their behavior, saves them, and publishes the recorded events. Infrastructure has three repositories (in-memory, SQLite, Redis); `STORAGE` picks one at startup, and the default, `memory`, loses data on restart.

## Layout

```
ddd/
  mix.exs                                         project, deps (plug, bandit, jason, exqlite, redix), `test` alias
  .formatter.exs                                  formatter config
  .gitignore                                      ignores _build/, deps/, todos.db*
  lib/todos_ddd/
    application.ex                                OTP application / composition root: reads PORT and STORAGE, starts the chosen repository and Bandit, wires deps
    todo/                                         bounded context `todo`
      domain/
        todo.ex                                   aggregate root: Todo struct and its behavior; records events
        todo_id.ex                                value object: TodoId (positive integer)
        title.ex                                  value object: Title (trimmed, 1-200 chars, must be a string)
        description.ex                            value object: Description (0-2000 chars, must be a string)
        events.ex                                 domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
        todo_repository.ex                        repository interface (@behaviour): next_id, find_by_id, find_all, save, delete
      application/
        todo_application_service.ex               application service: one function per use case; load, act, save, publish
        event_publisher.ex                        port (@behaviour) the service publishes events through
      infrastructure/
        in_memory_todo_repository.ex              repository implementation backed by an Agent
        sqlite_todo_repository.ex                 repository implementation on SQLite (GenServer owning an Exqlite connection)
        redis_todo_repository.ex                  repository implementation on Redis (named Redix connection)
        logging_event_publisher.ex                event publisher that logs each event with Logger
        http/
          todo_router.ex                          HTTP interface: Plug.Router; JSON in, PATCH body -> service, aggregate -> JSON
  test/
    test_helper.exs                               starts ExUnit
    todo/domain/value_objects_test.exs            Title, Description, TodoId construction rules
    todo/domain/todo_test.exs                     aggregate behavior and recorded events
    todo/application/todo_application_service_test.exs  service with fake repository and publisher
    todo/infrastructure/sqlite_todo_repository_test.exs  SQLite repository against a temp file, including id reuse across reopen
    todo/infrastructure/redis_todo_repository_test.exs   Redis repository; skipped when Redis is not reachable
```

## How the architecture is applied

- **Aggregate root.** `domain/todo.ex` defines `%Todo{}` and the only functions that change it: `create/4`, `rename/3`, `change_description/3`, `complete/2`, `reopen/2`, `delete/2`. Each returns `{:ok, todo}` so the service can chain them in a `with`. Elixir structs cannot hide fields, so "no public setters" is a convention: no code outside this module builds or updates a `%Todo{}` with `%{todo | ...}`. `complete/2` on a completed todo and `rename/3` to the same title return the todo unchanged and record no event.
- **Value objects.** `TodoId`, `Title`, and `Description` are structs with a `new/1` constructor that returns `{:ok, struct}` or `{:error, {:invalid, message}}`. `Title.new/1` trims and rejects non-strings, blank values, and values over 200 characters. The aggregate's functions pattern-match on `%Title{}` and `%Description{}`, so they only accept values that passed validation.
- **Domain events.** `domain/events.ex` defines one struct per event. Aggregate functions add events to the `events` field. `Todo.pull_events/1` returns them in order and clears the list. The service calls it before saving, so stored aggregates never carry events, and publishes the events only after `save` returns `:ok`. Description changes record no event because ARCHITECTURE.md does not list one.
- **Repository.** `domain/todo_repository.ex` is a `@behaviour` in the domain layer and works in whole aggregates keyed by `TodoId`. `infrastructure/in_memory_todo_repository.ex` implements it with an Agent holding `%{next_id, todos}`. `next_id/0` only increases, so ids are never reused. The service calls it only after the title and description have been validated, so a rejected request does not use up an id.
- **Application service.** `application/todo_application_service.ex` takes `deps = %{repo: module, publisher: module}` as its first argument, so it never names an infrastructure module. Its `update/3` turns a PATCH into domain verbs: `title` -> `Title.new` + `Todo.rename`, `description` -> `Description.new` + `Todo.change_description`, `completed: true` -> `Todo.complete`, `completed: false` -> `Todo.reopen`, anything else for `completed` -> 400. Errors are `{:error, :not_found}` or `{:error, {:invalid, message}}`.
- **Infrastructure.** `infrastructure/http/todo_router.ex` reads and decodes the body itself, so malformed JSON becomes a 400 instead of a raised `Plug.Parsers.ParseError`. It parses the path id, passes raw values to the service, and maps results to status codes. Type checks for `title` and `description` are in the value objects; the check for `completed` is in the service. `application.ex` passes `[repo: repo, publisher: LoggingEventPublisher]` to the router as Plug options (`copy_opts_to_assign: :deps`), where `repo` is the module `STORAGE` selected.

## Request walk-through: `PATCH /todos/1 {"completed": true}`

1. Bandit receives the request and calls `TodosDdd.Todo.Infrastructure.Http.TodoRouter`.
2. The `:read_json` plug decodes the body into `{:ok, %{"completed" => true}}` in `conn.assigns.json`. The `patch "/todos/:id"` route parses `"1"` into `1` and keeps only the `title`, `description`, and `completed` keys: `%{completed: true}`.
3. The router calls `TodoApplicationService.update(deps, 1, %{completed: true})`.
4. The service builds `%TodoId{value: 1}` with `TodoId.new/1` and calls `repo.find_by_id/1`. `InMemoryTodoRepository` returns `{:ok, %Todo{}}` from the Agent, or `{:error, :not_found}`, which becomes a 404.
5. No `title` or `description` key is present, so those steps are skipped. `completed: true` maps to `Todo.complete(todo, now)`, which sets `completed: true` and `updated_at` and records `%TodoCompleted{todo_id: %TodoId{value: 1}, occurred_at: now}`.
6. The service calls `Todo.pull_events/1`, then `repo.save(todo)`, which replaces the aggregate in the Agent's map.
7. After the save, the service calls `LoggingEventPublisher.publish([%TodoCompleted{}])`, which logs the event, and returns `{:ok, todo}`.
8. The router serializes the aggregate (unwrapping each value object's `value`) and sends `200` with the JSON body.

## Storage backends

`application.ex` (`repository/1`) reads `STORAGE` and returns the repository module plus the child spec that starts it. An unknown value prints an error and exits with status 1.

| `STORAGE` | Module | Library | Settings |
|-----------|--------|---------|----------|
| `memory` (default) | `infrastructure/in_memory_todo_repository.ex` | none (Agent) | none |
| `sqlite` | `infrastructure/sqlite_todo_repository.ex` | [exqlite](https://hex.pm/packages/exqlite), `Exqlite.Sqlite3` low-level API, no Ecto | `SQLITE_PATH` (default `todos.db`) |
| `redis` | `infrastructure/redis_todo_repository.ex` | [redix](https://hex.pm/packages/redix) | `REDIS_URL` (default `redis://localhost:6380`), `REDIS_PREFIX` (default `todos:elixir:ddd:`) |

- **SQLite.** A GenServer opens the file in `init/1`, creates the tables, and owns the connection. Every callback is a `GenServer.call`, so only one process touches the handle. The `todos` table is the one in API.md. Each value object is unwrapped into a column (`title.value` -> `title`), `completed` becomes `0`/`1`, and timestamps become RFC 3339 text. The domain asks for an id before the aggregate exists (`next_id/0`), so ids come from a one-row `todo_id_sequence` table (`INSERT ... ON CONFLICT DO UPDATE SET value = value + 1 RETURNING value`) instead of the row insert. That counter only grows, so ids are not reused after a delete or a restart. `save/1` is an upsert on `id`.
- **Redis.** `next_id/0` runs `INCR <prefix>next_id`. `save/1` runs `SET <prefix>todo:<id>` (JSON with the API's field names) and `ZADD <prefix>ids` in one `MULTI`. `find_all/0` reads ids with `ZRANGE` and the aggregates with `MGET`. `delete/1` runs `DEL` and `ZREM` together. The repository callbacks take no connection argument, so the Redix connection is registered under the module name and the prefix is kept in `:persistent_term`. The Redix connection is started only when `STORAGE=redis`.
- **Rebuilding aggregates.** Both adapters turn a row or JSON document back into a `%Todo{}` through `Todo.reconstitute/6` ([todo.ex](lib/todos_ddd/todo/domain/todo.ex)). `create/4` records `TodoCreated`, and loading a stored todo is not a creation, so the domain exposes this second constructor that records no events. It is the one domain change made for storage and adds no database code. The value objects are built as `%TodoId{}`, `%Title{}`, `%Description{}` without `new/1` because the values passed validation before they were saved.
- **Errors.** Both adapters raise on a database error (pattern-match on `{:ok, _}`, or `Redix.command!`). The request process crashes and Bandit returns 500. Elixir code usually lets an unexpected failure crash and relies on the supervisor rather than threading `{:error, reason}` through every layer, so the repository's return types did not change.

Files changed to add storage:

- added: `infrastructure/sqlite_todo_repository.ex`, `infrastructure/redis_todo_repository.ex`, `test/todo/infrastructure/*`
- changed: `application.ex` (reads `STORAGE`, binds to 127.0.0.1), `mix.exs` (deps), `.gitignore`, `test/test_helper.exs` (skips `:redis` tests when Redis is down)
- unchanged: everything in `domain/` and `application/`, including the `TodoRepository` behaviour

## Running locally

Prerequisites: Elixir 1.19 with Erlang/OTP 28 or 29.

```bash
cd elixir/ddd
mix deps.get
mix test                      # runs without starting the server (alias for `mix test --no-start`)
mix run --no-halt             # serves on http://localhost:8302; domain events appear in the log
PORT=9000 mix run --no-halt   # different port
STORAGE=sqlite mix run --no-halt                         # SQLite file ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db mix run --no-halt   # other file
STORAGE=redis mix run --no-halt                          # needs `docker compose up -d` at the repo root
```

The server listens on 127.0.0.1 only. `mix test` runs the Redis repository tests only when Redis answers at `REDIS_URL`.

Try it:

```bash
curl -s localhost:8302/todos
curl -s -X POST localhost:8302/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8302/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8302/todos/1
```

Smoke test, against a freshly started server with an empty store. SQLite and Redis keep data between runs, so reset first:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"  # STORAGE=sqlite
../../reset_storage.sh redis todos:elixir:ddd:  # STORAGE=redis
../../smoke_test.sh http://localhost:8302
```
