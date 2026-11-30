# Todo API in Go: Clean Architecture

This is the Todo REST API from [API.md](../../API.md), built with Clean Architecture as described in [ARCHITECTURE.md](../../ARCHITECTURE.md). The code is split into four layers: entities, use cases, interface adapters, and frameworks/drivers. Imports only point inward. HTTP, JSON, and logging use the standard library (`net/http`, `encoding/json`, `log/slog`). Storage is chosen at startup: an in-memory map (default, lost on restart), SQLite, or Redis. See [Storage backends](#storage-backends).

## Layout

```
go/clean/
  go.mod                                    module todos/clean; requires modernc.org/sqlite, github.com/redis/go-redis/v9
  .gitignore                                ignores todos.db*
  cmd/server/main.go                        frameworks & drivers: composition root, picks storage from STORAGE, HTTP server, graceful shutdown
  internal/entity/todo.go                   entities: Todo struct, title/description rules, ValidationError
  internal/entity/todo_test.go              entities: table-driven tests for NewTodo
  internal/usecase/ports.go                 use cases: TodoRepository port, ErrTodoNotFound
  internal/usecase/dto.go                   use cases: input DTOs (CreateTodoInput, UpdateTodoInput) and TodoOutput
  internal/usecase/list_todos.go            use case: ListTodos
  internal/usecase/get_todo.go              use case: GetTodo
  internal/usecase/create_todo.go           use case: CreateTodo
  internal/usecase/update_todo.go           use case: UpdateTodo (partial patch)
  internal/usecase/delete_todo.go           use case: DeleteTodo
  internal/usecase/update_todo_test.go      use cases: table-driven tests for UpdateTodo
  internal/adapter/memory/todo_repository.go  interface adapter: in-memory implementation of the TodoRepository port
  internal/adapter/persistence/sqlite.go    interface adapter: SQLite implementation of the TodoRepository port
  internal/adapter/persistence/redis.go     interface adapter: Redis implementation of the TodoRepository port
  internal/adapter/persistence/persistence_test.go  interface adapter: one contract test run against SQLite and Redis
  internal/adapter/httpapi/handler.go       interface adapter: routes, JSON decoding, HTTP to DTO translation
  internal/adapter/httpapi/presenter.go     interface adapter: TodoOutput to JSON, error to status code
```

## How the architecture is applied

Dependency direction, checked by the import lists:

| Package | Imports from this module |
|---|---|
| `internal/entity` | nothing |
| `internal/usecase` | `entity` |
| `internal/adapter/memory` | `entity`, `usecase` |
| `internal/adapter/persistence` | `entity`, `usecase` |
| `internal/adapter/httpapi` | `entity`, `usecase` |
| `cmd/server` | `usecase`, all adapters |

- **Entities** (`internal/entity/todo.go`). `NewTodo`, `SetTitle`, and `SetDescription` hold the rules: title trimmed, 1 to 200 characters; description up to 2000 characters. Violations return `*ValidationError`. The package has no JSON tags and no HTTP or storage imports.
- **Use cases** (`internal/usecase/*.go`). One struct per operation, each with an `Execute` method. Each takes plain values or an input DTO and returns `TodoOutput` or an error. They reach storage only through the `TodoRepository` interface in `ports.go`, which the use case package owns.
- **Adapters.** `memory.TodoRepository`, `persistence.SQLiteTodoRepository`, and `persistence.RedisTodoRepository` implement the port. It imports `usecase` to return `usecase.ErrTodoNotFound`, which is an outer layer depending on an inner one. `httpapi.Handler` decodes JSON into request structs, builds use case inputs, and passes `TodoOutput` through `present` to get the wire format (`id`, `created_at`, RFC 3339 strings). `writeUseCaseError` maps `*entity.ValidationError` to 400 and `ErrTodoNotFound` to 404.
- **Frameworks & drivers** (`cmd/server/main.go`). The only file that names every concrete type. `openRepository` builds the repository named by `STORAGE`, `main` passes it to each use case, puts the use cases in the handler, and runs `http.Server`.

The in-memory store (the map and mutex) and the repository adapter are one type. The SQLite and Redis adapters wrap a driver (`*sql.DB`, `*redis.Client`) that lives outside this module.

## One request: `PATCH /todos/1 {"completed": true}`

1. `http.ServeMux` matches the pattern `"PATCH /todos/{id}"` and calls `Handler.update` (`internal/adapter/httpapi/handler.go`).
2. `parseID` reads `r.PathValue("id")` and parses it with `strconv.ParseInt`. A non-integer, `0`, or a negative id returns 400.
3. `decode` reads the body into `patchRequest`. `Completed` becomes a pointer to `true`; `Title` and `Description` stay `nil` because the keys are missing. Malformed JSON, a body that is not an object (`[1]`, `null`), a `null` field, or `{"completed":"yes"}` returns 400.
4. The handler builds `usecase.UpdateTodoInput{ID: 1, Completed: &true}` and calls `UpdateTodo.Execute(r.Context(), in)` (`internal/usecase/update_todo.go`).
5. `Execute` calls `Repo.Get(ctx, 1)`. With the memory store, `memory.TodoRepository.Get` takes a read lock and returns a copy of the stored `entity.Todo`, or `ErrTodoNotFound` (404). SQLite runs a `SELECT`; Redis runs `GET <prefix>todo:1`.
6. The use case skips the nil title and description, sets `Completed = true`, and sets `UpdatedAt`.
7. `Repo.Update(ctx, t)` replaces the stored todo: map entry (memory), `UPDATE ... WHERE id = ?` (SQLite), or `SET ... XX` (Redis).
8. The use case returns `TodoOutput`. The handler calls `present` (`presenter.go`) and writes `200` with the JSON todo.

## Storage backends

`STORAGE` selects the repository in `openRepository` (`cmd/server/main.go`). Every option returns a value that satisfies `usecase.TodoRepository`, so the use cases and the HTTP adapter run the same code whichever store is active.

| `STORAGE` | Type | Library | Settings |
|---|---|---|---|
| `memory` (default) | `memory.TodoRepository` | standard library | none |
| `sqlite` | `persistence.SQLiteTodoRepository` | `database/sql` + `modernc.org/sqlite` (pure Go, no cgo) | `SQLITE_PATH`, default `todos.db` |
| `redis` | `persistence.RedisTodoRepository` | `github.com/redis/go-redis/v9` | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:go:clean:` |

Any other value exits with `unknown STORAGE "<value>": use memory, sqlite, or redis`.

**SQLite** (`internal/adapter/persistence/sqlite.go`). One `todos` table, schema as in [API.md](../../API.md), created on startup with `CREATE TABLE IF NOT EXISTS`. `scanTodo` maps a row to `entity.Todo`: `completed` 0/1 becomes a `bool`, and `created_at`/`updated_at` RFC 3339 text becomes `time.Time`. `Create` inserts without an id and reads it back with `LastInsertId`. `AUTOINCREMENT` makes SQLite keep the highest id it has issued, so deleted ids are not reused after a restart. `Update` and `Delete` return `ErrTodoNotFound` when no row was affected. The pool is limited to one connection because SQLite allows one writer at a time.

**Redis** (`internal/adapter/persistence/redis.go`). Keys as in API.md: `INCR <prefix>next_id` allocates the id, `<prefix>todo:<id>` holds the todo as JSON in the API resource shape, and the sorted set `<prefix>ids` (member and score = id) gives id order for `List` (`ZRANGE`, then `MGET`). The adapter has its own `redisTodo` struct with JSON tags, so `entity.Todo` stays free of encoding concerns. `Create` writes the JSON and the index entry in one `MULTI`/`EXEC`. `Update` uses `SET ... XX`, which only writes an existing key. `Delete` removes both the key and the index member.

**Files changed to add storage:**

- Added: `internal/adapter/persistence/sqlite.go`, `redis.go`, `persistence_test.go`, `.gitignore`.
- Changed: `cmd/server/main.go` (`openRepository`, bind to `127.0.0.1`), `go.mod`/`go.sum`.
- Not changed: `internal/entity/*` and `internal/usecase/*`. The `TodoRepository` port already took `context.Context` and returned `error` from every method, which is what a networked or on-disk store needs, so no interface change was required. `database/sql`, `modernc.org/sqlite`, and `go-redis` are imported only in `internal/adapter/persistence` and `cmd/server`.

`internal/adapter/httpapi/handler.go` also changed in this round, for API.md updates unrelated to storage: ids below 1, non-object bodies, and `null` fields now return 400.

## Run locally

Prerequisites: Go 1.26 or newer. `go run` downloads the modules in `go.mod`. Redis runs in Docker.

```bash
cd go/clean
go run ./cmd/server                                   # memory store, listens on 127.0.0.1:8101
PORT=9000 go run ./cmd/server                         # override the port
STORAGE=sqlite go run ./cmd/server                    # writes ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db go run ./cmd/server

(cd ../.. && docker compose up -d)                    # Redis on localhost:6380
STORAGE=redis go run ./cmd/server                     # keys under todos:go:clean:
```

Reset persisted data (run from the repo root):

```bash
./reset_storage.sh sqlite go/clean/todos.db
./reset_storage.sh redis todos:go:clean:
```

Tests:

```bash
go test ./...
go vet ./...
```

The SQLite tests use `:memory:` and a temp file. The Redis test skips itself when `REDIS_URL` (default `redis://localhost:6380`) is unreachable; it writes under a unique prefix and deletes its keys afterwards.

Try it:

```bash
curl -s localhost:8101/todos
curl -s -X POST localhost:8101/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8101/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -i localhost:8101/todos/1
```

Smoke test, against a freshly started server with an empty store (reset first for SQLite and Redis):

```bash
../../smoke_test.sh http://localhost:8101
```

Ctrl-C (SIGINT) or SIGTERM stops the server after in-flight requests finish, with a 5 second limit.

## Go notes

- **Errors are return values.** Go has no exceptions. A function that can fail returns `(result, error)` and the caller checks `if err != nil`. `errors.As` and `errors.Is` let `presenter.go` pick a status code by error type instead of by message text.
- **Interfaces belong to the consumer.** `TodoRepository` is declared in `usecase/ports.go`, where it is used. `memory.TodoRepository` never says it implements it; having the right methods is enough. That is how the use case layer avoids importing the adapter.
- **Pointer fields for optional JSON.** In `patchRequest`, a missing key leaves `*bool` as `nil`, while `false` gives a non-nil pointer to `false`. A plain `bool` would read both as `false`.
- **`context.Context` is passed down.** Every use case and repository method takes `ctx` first. It carries cancellation from `r.Context()`. The memory store ignores it, but the SQLite and Redis adapters pass it to `QueryContext`/`ExecContext` and to every go-redis command, so a query or network call stops when the client disconnects or a deadline passes.
- **`defer` for unlocking.** `defer r.mu.RUnlock()` runs when the function returns, on every path, so an early return cannot leave the mutex held.
- **`internal/` packages.** The Go toolchain refuses imports of `internal/...` from outside this module, so these packages are private to the app.
- **`database/sql` and blank imports.** `database/sql` is a driver-agnostic interface: `*sql.DB`, `Rows`, and `Tx` work the same for any database. A driver registers itself under a name in its `init` function. `import _ "modernc.org/sqlite"` runs that `init` without using any exported name (Go rejects unused imports otherwise), which makes `sql.Open("sqlite", path)` work.
- **`defer rows.Close()`.** A `*sql.Rows` holds a pooled connection until it is closed. Deferring `Close` right after the query releases it on every return path. With a one-connection pool, a leaked `Rows` would block every later query.
- **Swapping implementations.** `openRepository` returns `usecase.TodoRepository`, an interface. Each branch returns a different concrete type, and the caller cannot tell which one it got. Adding a store means a new type with the five methods and one `case` in the `switch`; no use case changes.
