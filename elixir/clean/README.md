# Todo API in Elixir: Clean Architecture

This is the Todo REST API from [API.md](../../API.md), written in Elixir with Plug, Bandit, and Jason, and organized as Clean Architecture layers (see [ARCHITECTURE.md](../../ARCHITECTURE.md)). The `Todo` entity holds the title and description rules. One use-case module per operation does the work and depends only on a `TodoRepository` behaviour that the use-case layer defines. The HTTP router and the three repositories (in-memory, SQLite, Redis) are adapters, and `TodosClean.Application` connects them. `STORAGE` picks the repository at startup; the default, `memory`, loses data on restart.

## Layout

```
clean/
  mix.exs                                         project, deps (plug, bandit, jason, exqlite, redix), `test` alias
  .formatter.exs                                  formatter config
  .gitignore                                      ignores _build/, deps/, todos.db*
  lib/todos_clean/
    application.ex                                frameworks & drivers: composition root; reads PORT and STORAGE, starts the chosen store and Bandit
    entities/
      todo.ex                                     entities: Todo struct, new/3 and update/3 with title/description rules
    use_cases/
      todo_repository.ex                          use cases: the TodoRepository port (@behaviour with @callbacks)
      list_todos.ex                               use case: ListTodos
      get_todo.ex                                 use case: GetTodo, with its Input DTO
      create_todo.ex                              use case: CreateTodo, with its Input DTO
      update_todo.ex                              use case: UpdateTodo (partial update), with its Input DTO
      delete_todo.ex                              use case: DeleteTodo, with its Input DTO
    adapters/
      in_memory_todo_repository.ex                interface adapter: implements the port with an Agent (the in-memory store)
      sqlite_todo_repository.ex                   interface adapter: implements the port on SQLite (GenServer owning an Exqlite connection)
      redis_todo_repository.ex                    interface adapter: implements the port on Redis (named Redix connection)
      http/
        todo_router.ex                            interface adapter: Plug.Router controller; JSON parsing, type checks, status codes
        todo_presenter.ex                         interface adapter: presenter, Todo entity -> JSON map
  test/
    test_helper.exs                               starts ExUnit
    entities/todo_test.exs                        entity rules
    use_cases/update_todo_test.exs                UpdateTodo against a fake repository
    adapters/sqlite_todo_repository_test.exs      SQLite adapter against a temp file, including id reuse across reopen
    adapters/redis_todo_repository_test.exs       Redis adapter; skipped when Redis is not reachable
```

## How the architecture is applied

Dependencies point inward: adapters depend on use cases, use cases depend on entities, and nothing depends outward.

- **Entities.** `entities/todo.ex` uses only the standard library. `Todo.new/3` trims the title, rejects blank or over-200-character titles and descriptions over 2000 characters, and returns `{:ok, todo}` or `{:error, message}`. `Todo.update/3` applies only the keys present in a changes map and runs the same checks. The entity does not know about JSON, HTTP, or the Agent.
- **Use cases.** Each module in `use_cases/` has one `execute` function that takes the repository module as its first argument and an `Input` struct as its second. They return `{:ok, %Todo{}}`, `:ok`, `{:error, :not_found}`, or `{:error, message}`. They alias `Entities.Todo` and nothing from `adapters/`.
- **Port.** `use_cases/todo_repository.ex` declares the repository contract as an Elixir `@behaviour` (`insert/1`, `list/0`, `get/1`, `save/1`, `delete/1`). It lives with the use cases because they are the code that needs it. `insert/1` assigns the id, so a request that fails validation never uses up an id.
- **Adapters.** `adapters/in_memory_todo_repository.ex` declares `@behaviour TodosClean.UseCases.TodoRepository`, so the compiler warns if a callback is missing. It keeps `%{next_id, todos}` in an Agent; the counter only increases, so ids are never reused. `adapters/http/todo_router.ex` reads and decodes the body itself (malformed JSON becomes a 400 instead of a raised `Plug.Parsers.ParseError`), checks that `title`/`description` are strings and `completed` is a boolean, builds the use case's `Input`, and maps results to 200/201/204/400/404. `todo_presenter.ex` converts the entity to the API's JSON shape, including RFC 3339 timestamps.
- **Composition root.** `application.ex` is the only module that names both the router and the concrete repositories. `repository/1` maps `STORAGE` to a repository module and its child spec, and the module is passed to the router as Plug options (`use Plug.Router, copy_opts_to_assign: :opts` puts them in `conn.assigns.opts`). The use-case tests pass a fake module in the same way.

Type checks such as "title must be a string" are in the router because they describe the JSON input. Rules that apply to any input, such as length and blank checks, are in the entity.

## Request walk-through: `PATCH /todos/1 {"completed": true}`

1. Bandit receives the request and calls `TodosClean.Adapters.Http.TodoRouter` (started in `application.ex` with `plug: {TodoRouter, repo: repo}`; with the default `STORAGE=memory`, `repo` is `InMemoryTodoRepository`).
2. The router's `:match` plug selects `patch "/todos/:id"`. The `:read_json` plug reads the body and stores `{:ok, %{"completed" => true}}` in `conn.assigns.json`.
3. The route parses `"1"` into `1` with `parse_id/1`, then `parse_changes/1` checks types and builds `%{completed: true}`. A non-boolean `completed` would stop here with a 400.
4. The router calls `UpdateTodo.execute(InMemoryTodoRepository, %UpdateTodo.Input{id: 1, changes: %{completed: true}})`.
5. `UpdateTodo` calls `repo.get(1)`. The repository runs `Agent.get` and returns `{:ok, %Todo{}}`, or `{:error, :not_found}`, which the router turns into a 404.
6. `UpdateTodo` calls `Todo.update(todo, %{completed: true}, now)`. The entity keeps the current title and description, re-checks them, sets `completed: true`, and sets `updated_at`.
7. `UpdateTodo` calls `repo.save(todo)`, which replaces the map entry in the Agent, and returns `{:ok, todo}`.
8. The router calls `TodoPresenter.present/1` and sends `200` with the JSON body.

## Storage backends

`application.ex` (`repository/1`) reads `STORAGE` and returns the repository module plus the child spec that starts it. An unknown value prints an error and exits with status 1.

| `STORAGE` | Module | Library | Settings |
|-----------|--------|---------|----------|
| `memory` (default) | `adapters/in_memory_todo_repository.ex` | none (Agent) | none |
| `sqlite` | `adapters/sqlite_todo_repository.ex` | [exqlite](https://hex.pm/packages/exqlite), `Exqlite.Sqlite3` low-level API, no Ecto | `SQLITE_PATH` (default `todos.db`) |
| `redis` | `adapters/redis_todo_repository.ex` | [redix](https://hex.pm/packages/redix) | `REDIS_URL` (default `redis://localhost:6380`), `REDIS_PREFIX` (default `todos:elixir:clean:`) |

- **SQLite.** A GenServer opens the file in `init/1`, creates the `todos` table from API.md, and owns the connection. Every callback is a `GenServer.call`, so only one process touches the handle. Each `%Todo{}` field maps to a column: `completed` becomes `0`/`1`, and `created_at`/`updated_at` become RFC 3339 text. `insert/1` runs `INSERT` and reads the id from `last_insert_rowid`. `AUTOINCREMENT` stops SQLite from handing out a deleted id again, including after a restart. `delete/1` checks `changes` to return `{:error, :not_found}`.
- **Redis.** `insert/1` runs `INCR <prefix>next_id`, then `SET <prefix>todo:<id>` (JSON with the API's field names) and `ZADD <prefix>ids` in one `MULTI`. `list/0` reads ids with `ZRANGE` and the todos with `MGET`. `delete/1` runs `DEL` and `ZREM` together and returns `{:error, :not_found}` when `DEL` removed nothing. The port's callbacks take no connection argument, so the Redix connection is registered under the module name and the prefix is kept in `:persistent_term`. The Redix connection is started only when `STORAGE=redis`.
- **Errors.** Both adapters raise on a database error (pattern-match on `{:ok, _}`, or `Redix.command!`). The request process crashes and Bandit returns 500. Elixir code usually lets an unexpected failure crash and relies on the supervisor rather than threading `{:error, reason}` through every layer, so the port's return types did not change.

Files changed to add storage:

- added: `adapters/sqlite_todo_repository.ex`, `adapters/redis_todo_repository.ex`, `test/adapters/*`
- changed: `application.ex` (reads `STORAGE`, binds to 127.0.0.1), `mix.exs` (deps), `.gitignore`, `test/test_helper.exs` (skips `:redis` tests when Redis is down)
- unchanged: everything in `entities/` and `use_cases/`, including the `TodoRepository` port

## Running locally

Prerequisites: Elixir 1.19 with Erlang/OTP 28 or 29.

```bash
cd elixir/clean
mix deps.get
mix test                      # runs without starting the server (alias for `mix test --no-start`)
mix run --no-halt             # serves on http://localhost:8301
PORT=9000 mix run --no-halt   # different port
STORAGE=sqlite mix run --no-halt                         # SQLite file ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db mix run --no-halt   # other file
STORAGE=redis mix run --no-halt                          # needs `docker compose up -d` at the repo root
```

The server listens on 127.0.0.1 only. `mix test` runs the Redis adapter tests only when Redis answers at `REDIS_URL`.

Try it:

```bash
curl -s localhost:8301/todos
curl -s -X POST localhost:8301/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8301/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8301/todos/1
```

Smoke test, against a freshly started server with an empty store. SQLite and Redis keep data between runs, so reset first:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"    # STORAGE=sqlite
../../reset_storage.sh redis todos:elixir:clean:  # STORAGE=redis
../../smoke_test.sh http://localhost:8301
```
