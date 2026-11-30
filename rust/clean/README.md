# Todo API: Rust, Clean Architecture

A Rust implementation of the Todo API in [../../API.md](../../API.md), organized as Clean Architecture layers (see [../../ARCHITECTURE.md](../../ARCHITECTURE.md)). It uses axum for HTTP and stores todos in memory (default), SQLite, or Redis, chosen at startup with `STORAGE`. Rust modules map one-to-one to the layers: `entities`, `use_cases`, `adapters`, and `main.rs` as the frameworks-and-drivers layer.

## Layout

```
Cargo.toml                          crate manifest (axum, tokio, serde, chrono, tracing, rusqlite, redis)
src/
  main.rs                           frameworks & drivers: composition root, reads PORT and STORAGE, picks the repository, starts the server
  entities.rs                       entities: Todo struct, title/description rules, ValidationError
  use_cases/
    mod.rs                          use cases: TodoRepository port, RepositoryError, TodoOutput DTO, UseCaseError
    list_todos.rs                   use case: ListTodos
    get_todo.rs                     use case: GetTodo
    create_todo.rs                  use case: CreateTodo + CreateTodoInput DTO
    update_todo.rs                  use case: UpdateTodo + UpdateTodoInput DTO (partial patch)
    delete_todo.rs                  use case: DeleteTodo
  adapters/
    mod.rs                          interface adapters: module list
    http.rs                         interface adapter: routes, controllers, request parsing, error -> HTTP mapping
    presenter.rs                    interface adapter: TodoOutput -> JSON (RFC 3339 timestamps)
    in_memory_repository.rs         interface adapter: TodoRepository implementation over an in-memory map
    sqlite_repository.rs            interface adapter: TodoRepository implementation over SQLite (rusqlite)
    redis_repository.rs             interface adapter: TodoRepository implementation over Redis (redis crate)
```

## How the architecture is applied

Dependencies point inward only. Each arrow below is a `use crate::...` that exists in the code; none goes the other way.

```
main.rs -> adapters -> use_cases -> entities
```

- **Entities** (`src/entities.rs`) import only `chrono` and `std`. `normalize_title` trims and enforces 1-200 characters; `validate_description` enforces at most 2000. Nothing here knows about HTTP, JSON, or storage.
- **Use cases** (`src/use_cases/`) are one struct per operation, each with an `execute` method. They take plain input DTOs (`CreateTodoInput`, `UpdateTodoInput`, or an id) and return `TodoOutput` or `UseCaseError`. They own the `TodoRepository` trait in `use_cases/mod.rs` and hold it as `Arc<dyn TodoRepository>`, so they never name a concrete store.
- **Interface adapters** (`src/adapters/`) depend on use cases and entities. `in_memory_repository.rs`, `sqlite_repository.rs`, and `redis_repository.rs` implement the port. `http.rs` turns HTTP requests into input DTOs and `UseCaseError` into status codes (`Invalid` -> 400, `NotFound` -> 404, `Repository` -> 500). `presenter.rs` turns `TodoOutput` into the JSON body. Request bodies arrive as raw `Bytes` and ids as `String`, and both are parsed in `http.rs`, so malformed JSON, non-object bodies, `null` fields, wrong types, and ids that are not positive integers (`abc`, `0`, `-1`) return 400 with `{"error": ...}` instead of axum's default 422 plain text.
- **Frameworks & drivers** (`src/main.rs`) is the composition root. It is the only file that names the concrete repositories and every use case, wires them, and starts axum.

The `update_todo.rs` tests use a `FakeRepo` defined in the test module, so the use case is tested without any adapter.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. axum routes `/todos/{id}` to `update` in `src/adapters/http.rs`.
2. `parse_id("1")` returns `1`. `parse_body` deserializes into `UpdateRequest`, where every field is `Option`. Absent fields stay `None`; `{"completed": "yes"}` fails here with 400.
3. The controller builds `UpdateTodoInput { title: None, description: None, completed: Some(true) }` and calls `UpdateTodo::execute` (`src/use_cases/update_todo.rs`).
4. `execute` calls `repo.find_by_id(1)` through the port; a miss returns `UseCaseError::NotFound`. It applies only the `Some` fields, running `normalize_title` / `validate_description` from `src/entities.rs` for text fields, sets `updated_at`, and calls `repo.save`.
5. `InMemoryTodoRepository::save` (`src/adapters/in_memory_repository.rs`) takes the write lock and replaces the entry in the map.
6. `execute` returns a `TodoOutput`; `presenter.rs` converts it to `TodoJson` and axum responds `200`.

Each repository call takes the lock separately, so two concurrent PATCHes to the same todo are last-write-wins.

## Storage backends

`build_repository` in `src/main.rs` reads `STORAGE` and returns an `Arc<dyn TodoRepository>`; the use cases receive that trait object and never learn which store is behind it. `rusqlite` and `redis` are imported only in the two adapter files and `main.rs`.

| `STORAGE` | Adapter | Library |
|---|---|---|
| `memory` (default) | `src/adapters/in_memory_repository.rs` | std `BTreeMap` + `RwLock` |
| `sqlite` | `src/adapters/sqlite_repository.rs` | `rusqlite` 0.43, `bundled` feature (compiles SQLite in, no system library needed) |
| `redis` | `src/adapters/redis_repository.rs` | `redis` 1.8, synchronous `Connection` |

Settings: `SQLITE_PATH` (default `todos.db`), `REDIS_URL` (default `redis://localhost:6380`), `REDIS_PREFIX` (default `todos:rust:clean:`). An unknown `STORAGE` value prints an error and exits with status 1. A database that cannot be opened or reached also stops startup.

**SQLite.** The adapter creates the `todos` table from API.md on open. A row maps field by field to `Todo`: `completed` is `0`/`1`, `created_at`/`updated_at` are RFC 3339 UTC text. The port allocates the id (`next_id`) before `save`, so ids come from a second table, `todo_ids (id INTEGER PRIMARY KEY AUTOINCREMENT)`: `next_id` inserts a row, reads the new id, and deletes the row in one transaction. `AUTOINCREMENT` records the highest id in `sqlite_sequence`, so ids are not reused after deletes or restarts. `save` is an upsert (`INSERT ... ON CONFLICT(id) DO UPDATE`).

**Redis.** Keys follow API.md under the prefix: `next_id` (`INCR` in `next_id`), `todo:<id>` (JSON in the API resource shape), and `ids` (sorted set, score = id). `save` writes the JSON and the `ids` entry in one `MULTI`/`EXEC`; `delete` removes both the same way and reports whether the `DEL` hit a key. `find_all` reads `ZRANGE ids 0 -1`, then `MGET` on the todo keys. The JSON goes through a private `StoredTodo` struct in the adapter, so `entities.rs` has no serde derive.

Both adapters keep one connection behind a `Mutex`, because `rusqlite::Connection` is not `Sync` and the sync Redis connection needs `&mut`. The calls block the tokio worker thread while they run; acceptable for a local demo, not for a loaded service.

### What changed to add storage

| File | Layer | Change |
|---|---|---|
| `src/adapters/sqlite_repository.rs`, `src/adapters/redis_repository.rs` | interface adapters | new |
| `src/adapters/in_memory_repository.rs` | interface adapters | wrap results in `Ok` |
| `src/adapters/http.rs` | interface adapters | `Repository` -> 500; `list` returns `Result` |
| `src/adapters/mod.rs`, `src/main.rs`, `Cargo.toml` | adapters / drivers | register modules, choose store, add dependencies |
| `src/use_cases/mod.rs` | use cases | port methods return `Result<_, RepositoryError>`; `UseCaseError::Repository` |
| `create_todo.rs`, `get_todo.rs`, `list_todos.rs`, `update_todo.rs`, `delete_todo.rs` | use cases | add `?` after each repository call; `ListTodos::execute` returns `Result` |
| `src/entities.rs` | entities | unchanged |

Why the port changed: the original methods returned plain values (`fn save(&self, todo: Todo)`, `fn find_by_id(..) -> Option<Todo>`), which cannot report a failed disk write or a dropped Redis connection. The only options were to panic inside the adapter or to let the port return errors. The change is limited to wrapping each return type in `Result<_, RepositoryError>`. `RepositoryError` is a plain message string defined in `use_cases`, so no `rusqlite` or `redis` type crosses into the inner layers, and the use-case logic (validation, patch rules, not-found handling) is unchanged.

## Run locally

Prerequisites: Rust toolchain (cargo 1.95 tested). `python3` and `curl` for the smoke test.

```bash
cargo run                     # in-memory store, listens on 127.0.0.1:8201
PORT=9000 cargo run           # override the port
cargo test                    # entity rules, UpdateTodo, SQLite adapter, Redis adapter
```

`cargo test` runs the SQLite adapter tests against `:memory:` and a temp file. The Redis adapter test uses `REDIS_URL` (default `redis://localhost:6380`) under a unique prefix and passes without checking anything if Redis is not reachable.

SQLite and Redis:

```bash
STORAGE=sqlite cargo run                           # creates ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db cargo run

(cd ../.. && docker compose up -d)                 # Redis on localhost:6380
STORAGE=redis cargo run
STORAGE=redis REDIS_PREFIX=mine: cargo run
```

Persistent stores keep data between runs. Reset before running the smoke test:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:rust:clean:
```

```bash
curl -s localhost:8201/todos
curl -s -X POST localhost:8201/todos -H 'content-type: application/json' -d '{"title":"Buy milk"}'
curl -s -X PATCH localhost:8201/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8201/todos/1
```

Smoke test against a fresh server:

```bash
../../smoke_test.sh http://localhost:8201
```
