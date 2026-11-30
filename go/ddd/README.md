# Todo API in Go: Domain-Driven Design

This is the Todo REST API from [API.md](../../API.md), built with tactical DDD patterns as described in [ARCHITECTURE.md](../../ARCHITECTURE.md). All code lives in one bounded context, `internal/todo`, split into `domain` (the `Todo` aggregate, value objects, events, repository interface), `application` (the application service), and `infrastructure` (repositories, event logger, HTTP). A PATCH request is translated into domain verbs such as `Complete` and `Rename`, and each state change records a domain event that is logged after the save. HTTP, JSON, and logging use the standard library. Storage is chosen at startup: an in-memory map (default, lost on restart), SQLite, or Redis. See [Storage backends](#storage-backends).

## Layout

```
go/ddd/
  go.mod                                              module todos/ddd; requires modernc.org/sqlite, github.com/redis/go-redis/v9
  .gitignore                                          ignores todos.db*
  cmd/server/main.go                                  composition root: picks repository from STORAGE, wires publisher, service, HTTP; graceful shutdown
  internal/todo/domain/todo.go                        aggregate root: Todo with CreateTodo, RestoreTodo, Rename, ChangeDescription, Complete, Reopen, Delete
  internal/todo/domain/values.go                      value objects: TodoID, Title, Description
  internal/todo/domain/events.go                      domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
  internal/todo/domain/errors.go                      domain errors: ErrTodoNotFound, ValidationError
  internal/todo/domain/repository.go                  repository interface: NextID, FindByID, FindAll, Save, Delete
  internal/todo/domain/todo_test.go                   table-driven tests for value objects and aggregate events
  internal/todo/application/service.go                application service: TodoApplicationService, EventPublisher port, TodoDTO
  internal/todo/application/service_test.go           table-driven tests for TodoApplicationService.UpdateTodo
  internal/todo/infrastructure/memory_repository.go   infrastructure: in-memory TodoRepository
  internal/todo/infrastructure/persistence/sqlite.go  infrastructure: SQLite TodoRepository
  internal/todo/infrastructure/persistence/redis.go   infrastructure: Redis TodoRepository
  internal/todo/infrastructure/persistence/persistence_test.go  infrastructure: one contract test run against SQLite and Redis
  internal/todo/infrastructure/log_publisher.go       infrastructure: EventPublisher that logs events with slog
  internal/todo/infrastructure/http_handler.go        infrastructure: HTTP interface (routes, JSON, error to status code)
```

## How the architecture is applied

- **Aggregate root** (`domain/todo.go`). Every field of `Todo` is unexported, so other packages cannot assign to them. State changes only through `CreateTodo`, `Rename`, `ChangeDescription`, `Complete`, `Reopen`, and `Delete`. Each method enforces its own rule: `Complete` on a completed todo does nothing, and `Rename` to the same title does nothing.
- **Value objects** (`domain/values.go`). `Title` and `Description` are structs with one unexported field. The only way to get one from another package is `NewTitle` / `NewDescription`, which trim and validate, so the aggregate never holds an invalid title. They are compared by value (`title == t.title`). `TodoID` is a named `int64`, so a raw integer cannot be passed where an id is expected without a conversion.
- **Domain events** (`domain/events.go`). Behavior methods append events to the aggregate's `events` slice. `PullEvents` returns and clears them. The application service pulls them, saves the aggregate, and publishes only if the save succeeded (`saveAndPublish` in `application/service.go`). `infrastructure/log_publisher.go` logs each one.
- **Repository** (`domain/repository.go`). The interface lives in the domain and works in whole aggregates. `infrastructure/memory_repository.go` and the two adapters in `infrastructure/persistence` implement it. `FindByID` returns a new aggregate each call, so changes reach the store only through `Save`.
- **Application service** (`application/service.go`). `TodoApplicationService` has one method per API operation. It builds value objects, loads the aggregate, calls domain methods, saves, and publishes. It holds no business rules. It returns `TodoDTO`, so the HTTP layer never holds an aggregate it could call behavior on.
- **Ubiquitous language.** `{"completed": true}` becomes `todo.Complete(now)`, `{"completed": false}` becomes `todo.Reopen(now)`, and `{"title": ...}` becomes `todo.Rename(title, now)`.

Import direction: `domain` imports nothing from the module; `application` imports `domain`; `infrastructure` imports both; `infrastructure/persistence` imports `domain`; `cmd/server` imports `domain` (for the repository type), `application`, `infrastructure`, and `infrastructure/persistence`.

## One request: `PATCH /todos/1 {"completed": true}`

1. `http.ServeMux` matches `"PATCH /todos/{id}"` and calls `HTTPHandler.update` (`infrastructure/http_handler.go`).
2. `parseID` parses `r.PathValue("id")`. A non-integer, `0`, or a negative id returns 400.
3. `decode` fills `patchRequest`. `Completed` is a pointer to `true`; `Title` and `Description` stay `nil`. Malformed JSON, a body that is not an object (`[1]`, `null`), a `null` field, or a wrong type returns 400.
4. The handler calls `Service.UpdateTodo(r.Context(), 1, UpdateTodoCommand{Completed: &true})` (`application/service.go`).
5. No title or description was sent, so no value objects are built. The service calls `repo.FindByID(ctx, TodoID(1))`, which returns the aggregate or `ErrTodoNotFound` (404). The memory store copies its stored value; SQLite and Redis read a row or JSON and rebuild the aggregate with `domain.RestoreTodo`.
6. Because `*cmd.Completed` is `true`, the service calls `todo.Complete(now)`. The aggregate sets `completed`, updates `updatedAt`, and records `TodoCompleted` (`domain/todo.go`).
7. `saveAndPublish` pulls the events, calls `repo.Save` (map write under the lock, SQLite upsert, or Redis `SET` + `ZADD`), then calls `publisher.Publish`. The log shows `msg="domain event" name=TodoCompleted`.
8. The service returns `TodoDTO`. The handler renders it with `render` and writes `200` with the JSON todo.

## Storage backends

`STORAGE` selects the repository in `openRepository` (`cmd/server/main.go`). Every option returns a value that satisfies `domain.TodoRepository`, so the application service and the HTTP handler run the same code whichever store is active.

| `STORAGE` | Type | Library | Settings |
|---|---|---|---|
| `memory` (default) | `infrastructure.MemoryTodoRepository` | standard library | none |
| `sqlite` | `persistence.SQLiteTodoRepository` | `database/sql` + `modernc.org/sqlite` (pure Go, no cgo) | `SQLITE_PATH`, default `todos.db` |
| `redis` | `persistence.RedisTodoRepository` | `github.com/redis/go-redis/v9` | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:go:ddd:` |

Any other value exits with `unknown STORAGE "<value>": use memory, sqlite, or redis`.

**SQLite** (`infrastructure/persistence/sqlite.go`). The `todos` table matches [API.md](../../API.md). The repository interface allocates ids in `NextID` before the aggregate exists, so the adapter adds a second table, `todo_ids (id INTEGER PRIMARY KEY AUTOINCREMENT)`, as API.md allows. `NextID` inserts a row there and returns its id; `AUTOINCREMENT` keeps the highest id ever issued, so ids are not reused after a delete or a restart. `Save` is an upsert (`INSERT ... ON CONFLICT(id) DO UPDATE`). Reading a row goes through `domain.NewTitle`, `domain.NewDescription`, and `domain.RestoreTodo`; `completed` 0/1 becomes a `bool` and RFC 3339 text becomes `time.Time`. The pool is limited to one connection because SQLite allows one writer at a time.

**Redis** (`infrastructure/persistence/redis.go`). Keys as in API.md: `NextID` is `INCR <prefix>next_id`, `<prefix>todo:<id>` holds the todo as JSON in the API resource shape, and the sorted set `<prefix>ids` (member and score = id) gives id order for `FindAll` (`ZRANGE`, then `MGET`). The adapter copies the aggregate into a `redisTodo` struct with JSON tags through its getters, and back through `RestoreTodo`. `Save` writes the JSON and the index entry in one `MULTI`/`EXEC`. `Delete` removes both.

Neither adapter stores domain events. The application service pulls them before `Save`, and a loaded aggregate starts with none.

**Files changed to add storage:**

- Added: `internal/todo/infrastructure/persistence/sqlite.go`, `redis.go`, `persistence_test.go`, `.gitignore`.
- Changed: `cmd/server/main.go` (`openRepository`, bind to `127.0.0.1`), `go.mod`/`go.sum`.
- Changed in the domain: `domain/todo.go` gained `RestoreTodo`. Nothing in `application/` changed, and `domain.TodoRepository` is unchanged (it already took `context.Context` and returned `error`).

Why `RestoreTodo` was needed: every field of `Todo` is unexported, so only code in `package domain` can set them. The memory repository gets around this by storing `domain.Todo` values and copying them, but a database returns plain strings and integers. The only existing constructor, `CreateTodo`, records a `TodoCreated` event and cannot set `completed` or a separate `updatedAt`. `RestoreTodo` takes the stored state and records no event, since loading is not a change. It imports nothing new, and the domain still has no database imports: `database/sql`, `modernc.org/sqlite`, and `go-redis` appear only in `infrastructure/persistence` and `cmd/server`.

`infrastructure/http_handler.go` also changed in this round, for API.md updates unrelated to storage: ids below 1, non-object bodies, and `null` fields now return 400.

## Run locally

Prerequisites: Go 1.26 or newer. `go run` downloads the modules in `go.mod`. Redis runs in Docker.

```bash
cd go/ddd
go run ./cmd/server                                   # memory store, listens on 127.0.0.1:8102
PORT=9000 go run ./cmd/server                         # override the port
STORAGE=sqlite go run ./cmd/server                    # writes ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db go run ./cmd/server

(cd ../.. && docker compose up -d)                    # Redis on localhost:6380
STORAGE=redis go run ./cmd/server                     # keys under todos:go:ddd:
```

Reset persisted data (run from the repo root):

```bash
./reset_storage.sh sqlite go/ddd/todos.db
./reset_storage.sh redis todos:go:ddd:
```

Tests:

```bash
go test ./...
go vet ./...
```

The SQLite tests use `:memory:` and a temp file. The Redis test skips itself when `REDIS_URL` (default `redis://localhost:6380`) is unreachable; it writes under a unique prefix and deletes its keys afterwards.

Try it:

```bash
curl -s localhost:8102/todos
curl -s -X POST localhost:8102/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8102/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -i localhost:8102/todos/1
```

Smoke test, against a freshly started server with an empty store (reset first for SQLite and Redis):

```bash
../../smoke_test.sh http://localhost:8102
```

Ctrl-C (SIGINT) or SIGTERM stops the server after in-flight requests finish, with a 5 second limit.

## Go notes

- **Errors are return values.** Go has no exceptions. `NewTitle` returns `(Title, error)` and the caller checks `if err != nil`. `errors.As` and `errors.Is` in `http_handler.go` pick a status code by error type instead of by message text.
- **Interfaces belong to the consumer.** `TodoRepository` is declared in `domain`, and `EventPublisher` in `application`, where each is used. The infrastructure types never say they implement them; having the right methods is enough. That keeps `domain` and `application` free of infrastructure imports.
- **Pointer fields for optional JSON.** In `patchRequest`, a missing key leaves `*bool` as `nil`, while `false` gives a non-nil pointer to `false`. That difference decides whether `Reopen` is called.
- **`context.Context` is passed down.** Service and repository methods take `ctx` first. It carries cancellation from `r.Context()`. The memory store ignores it, but the SQLite and Redis adapters pass it to `QueryContext`/`ExecContext` and to every go-redis command, so a query or network call stops when the client disconnects or a deadline passes.
- **`defer` for unlocking.** `defer r.mu.Unlock()` runs when the function returns, on every path, so an early return cannot leave the mutex held.
- **`internal/` packages.** The Go toolchain refuses imports of `internal/...` from outside this module, so these packages are private to the app.
- **Unexported fields enforce encapsulation.** Lowercase names are visible only inside their package. Go has no `private` keyword; that is how `Todo` has no setters.
- **`database/sql` and blank imports.** `database/sql` is a driver-agnostic interface: `*sql.DB`, `Rows`, and `Tx` work the same for any database. A driver registers itself under a name in its `init` function. `import _ "modernc.org/sqlite"` runs that `init` without using any exported name (Go rejects unused imports otherwise), which makes `sql.Open("sqlite", path)` work.
- **`defer rows.Close()`.** A `*sql.Rows` holds a pooled connection until it is closed. Deferring `Close` right after the query releases it on every return path. With a one-connection pool, a leaked `Rows` would block every later query.
- **Swapping implementations.** `openRepository` returns `domain.TodoRepository`, an interface. Each branch returns a different concrete type, and `NewTodoApplicationService` cannot tell which one it got. Adding a store means a new type with the five methods and one `case` in the `switch`; the domain and application packages do not change.
