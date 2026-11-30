# Todo API: Rust, Domain-Driven Design

A Rust implementation of the Todo API in [../../API.md](../../API.md), organized around one bounded context, `todo`, with tactical DDD patterns (see [../../ARCHITECTURE.md](../../ARCHITECTURE.md)). A `Todo` aggregate built from value objects owns the rules, an application service loads and saves aggregates and publishes their domain events, and infrastructure supplies three repositories (in-memory, SQLite, Redis, chosen at startup with `STORAGE`), a logging event publisher, and the axum HTTP interface.

## Layout

```
Cargo.toml                            crate manifest (axum, tokio, serde, chrono, tracing, rusqlite, redis)
src/
  main.rs                             entry point: reads STORAGE, builds infrastructure and the application service, starts the server
  todo/
    mod.rs                            bounded context `todo`
    domain/
      mod.rs                          domain layer exports
      todo.rs                         aggregate root: Todo (create, reconstitute, rename, change_description, complete, reopen, delete)
      values.rs                       value objects: TodoId, Title, Description
      events.rs                       domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
      errors.rs                       domain errors: TodoError (including Repository)
      repository.rs                   repository interface: TodoRepository, RepositoryError
    application/
      mod.rs                          application layer exports
      service.rs                      application service: TodoApplicationService, CreateTodo/UpdateTodo commands, EventPublisher port
    infrastructure/
      mod.rs                          infrastructure layer exports
      memory_repository.rs            repository implementation: InMemoryTodoRepository
      sqlite_repository.rs            repository implementation: SqliteTodoRepository (rusqlite)
      redis_repository.rs             repository implementation: RedisTodoRepository (redis crate)
      event_publisher.rs              event publisher: LoggingEventPublisher (writes events to the log)
      http.rs                         HTTP interface: routes, request parsing, JSON rendering, error -> status mapping
```

## How the architecture is applied

- **Aggregate root.** `Todo` in `src/todo/domain/todo.rs` has private fields and no setters. State changes only through `create`, `rename`, `change_description`, `complete`, `reopen`, and `delete`. Each method records an event in the aggregate's `events` list. `complete` on a completed todo, `reopen` on an open one, and `rename` to the same title change nothing and record nothing. ARCHITECTURE.md lists no event for description changes, so `change_description` records none.
- **Value objects.** `src/todo/domain/values.rs`. `Title::new` trims and rejects blank or over 200 characters; `Description::new` rejects over 2000. The inner `String` is private, so a `Title` that broke these rules cannot be constructed. `TodoId` wraps `u64`.
- **Domain events.** `TodoEvent` in `src/todo/domain/events.rs`. The application service drains them with `take_events()`, saves, then passes them to the `EventPublisher` port (`src/todo/application/service.rs`). `LoggingEventPublisher` (`src/todo/infrastructure/event_publisher.rs`) logs each one with `tracing`.
- **Repository.** The `TodoRepository` trait (`next_id`, `find_by_id`, `find_all`, `save`, `delete`) lives in `src/todo/domain/repository.rs` and deals in whole `Todo` aggregates. `InMemoryTodoRepository` implements it with a `BTreeMap<TodoId, Todo>` behind an `RwLock`; the map's ordering gives `find_all` its sort by id. The SQLite and Redis implementations are described under [Storage backends](#storage-backends).
- **Application service.** `TodoApplicationService` holds no business rules. Each method builds value objects from the command, loads the aggregate, calls a domain verb, saves, and publishes. `update` turns the PATCH into verbs: `title` -> `rename`, `description` -> `change_description`, `completed: true` -> `complete`, `completed: false` -> `reopen`.
- **Dependency direction.** `domain` imports nothing from `application` or `infrastructure`. `application` imports `domain`. `infrastructure` imports both. `main.rs` is the only place that picks concrete implementations, including the store.
- **HTTP boundary.** `http.rs` reads bodies as raw `Bytes` and ids as `String` and parses them itself, so malformed JSON, non-object bodies, `null` fields, wrong types, and ids that are not positive integers (`abc`, `0`, `-1`) return 400 with `{"error": ...}` instead of axum's default 422 plain text. `TodoError::NotFound` maps to 404, `TodoError::Repository` to 500 (the detail goes to the log, not the response), and the validation variants to 400.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. axum routes `/todos/{id}` to `update` in `src/todo/infrastructure/http.rs`.
2. `parse_id("1")` returns `TodoId(1)`. `parse_body` deserializes into `UpdateRequest`, whose fields are all `Option`, so absent fields stay `None`. `{"completed": "yes"}` fails here with 400.
3. The handler builds the `UpdateTodo { completed: Some(true), .. }` command and calls `TodoApplicationService::update` (`src/todo/application/service.rs`).
4. `update` builds `Title`/`Description` value objects for any text fields (none here), then loads the aggregate with `repo.find_by_id`. A miss returns `TodoError::NotFound` (404).
5. `completed: Some(true)` becomes `todo.complete(now)` (`src/todo/domain/todo.rs`), which sets `completed`, bumps `updated_at`, and records `TodoCompleted`.
6. `save_and_publish` takes the events off the aggregate, calls `repo.save(&todo)` (`InMemoryTodoRepository` replaces the map entry under the write lock), then calls `publisher.publish(&events)`, which logs `TodoCompleted { id: TodoId(1) }`.
7. The handler renders the aggregate as JSON with RFC 3339 timestamps and responds `200`.

Each repository call takes the lock separately, so two concurrent PATCHes to the same todo are last-write-wins.

## Storage backends

`build_repository` in `src/main.rs` reads `STORAGE` and returns an `Arc<dyn TodoRepository>`, which goes into `TodoApplicationService::new`. The application service and the domain never learn which store is behind it. `rusqlite` and `redis` are imported only in the two repository files under `infrastructure/` and in `main.rs`.

| `STORAGE` | Repository | Library |
|---|---|---|
| `memory` (default) | `src/todo/infrastructure/memory_repository.rs` | std `BTreeMap` + `RwLock` |
| `sqlite` | `src/todo/infrastructure/sqlite_repository.rs` | `rusqlite` 0.43, `bundled` feature (compiles SQLite in, no system library needed) |
| `redis` | `src/todo/infrastructure/redis_repository.rs` | `redis` 1.8, synchronous `Connection` |

Settings: `SQLITE_PATH` (default `todos.db`), `REDIS_URL` (default `redis://localhost:6380`), `REDIS_PREFIX` (default `todos:rust:ddd:`). An unknown `STORAGE` value prints an error and exits with status 1. A database that cannot be opened or reached also stops startup.

**Saving and loading the aggregate.** Saving reads the aggregate through its getters (`id()`, `title().as_str()`, ...). Loading rebuilds `Title` and `Description` through their constructors, so a row that breaks the rules (for example a 300-character title written by hand) becomes a `RepositoryError` instead of an invalid aggregate. The aggregate itself is rebuilt with `Todo::reconstitute`, which records no events: loading a todo is not something that happened in the domain.

**SQLite.** The repository creates the `todos` table from API.md on open. One row per aggregate: `completed` is `0`/`1`, `created_at`/`updated_at` are RFC 3339 UTC text. `next_id` runs before `save`, so ids come from a second table, `todo_ids (id INTEGER PRIMARY KEY AUTOINCREMENT)`: `next_id` inserts a row, reads the new id, and deletes the row in one transaction. `AUTOINCREMENT` records the highest id in `sqlite_sequence`, so ids are not reused after deletes or restarts. `save` is an upsert (`INSERT ... ON CONFLICT(id) DO UPDATE`).

**Redis.** Keys follow API.md under the prefix: `next_id` (`INCR` in `next_id`), `todo:<id>` (JSON in the API resource shape), and `ids` (sorted set, score = id). `save` writes the JSON and the `ids` entry in one `MULTI`/`EXEC`; `delete` removes both the same way. `find_all` reads `ZRANGE ids 0 -1`, then `MGET` on the todo keys. The JSON goes through a private `StoredTodo` struct in the repository file, so the domain has no serde derive.

Both repositories keep one connection behind a `Mutex`, because `rusqlite::Connection` is not `Sync` and the sync Redis connection needs `&mut`. The calls block the tokio worker thread while they run; acceptable for a local demo, not for a loaded service.

### What changed to add storage

| File | Layer | Change |
|---|---|---|
| `infrastructure/sqlite_repository.rs`, `infrastructure/redis_repository.rs` | infrastructure | new |
| `infrastructure/memory_repository.rs` | infrastructure | wrap results in `Ok` |
| `infrastructure/http.rs` | infrastructure | `TodoError::Repository` -> 500; `list` returns `Result` |
| `infrastructure/mod.rs`, `src/main.rs`, `Cargo.toml` | infrastructure / entry point | register modules, choose store, add dependencies |
| `domain/repository.rs` | domain | methods return `Result<_, RepositoryError>`; `RepositoryError` defined here |
| `domain/errors.rs` | domain | `TodoError::Repository(RepositoryError)` and `From` impl |
| `domain/todo.rs` | domain | `Todo::reconstitute` |
| `domain/mod.rs` | domain | export `RepositoryError` |
| `application/service.rs` | application | add `?` after each repository call; `list` and `save_and_publish` return `Result` |
| `domain/values.rs`, `domain/events.rs`, `application/mod.rs` | domain / application | unchanged |

Why the domain changed:

- **Fallible repository.** The original trait returned plain values (`fn save(&self, todo: &Todo)`, `fn find_by_id(..) -> Option<Todo>`), which cannot report a failed disk write or a dropped Redis connection. The only options were to panic inside the repository or let the trait return errors. The change wraps each return type in `Result<_, RepositoryError>`. `RepositoryError` is a message string, so no `rusqlite` or `redis` type enters the domain. The service also publishes events only after `save` returns `Ok`, so a failed write publishes nothing.
- **`Todo::reconstitute`.** `Todo`'s fields are private and its only constructor, `create`, sets `completed = false`, sets both timestamps to the same instant, and records `TodoCreated`. A repository that reads a stored todo needs to rebuild it with its saved state and no events, and Rust privacy stops code outside `domain::todo` from doing that. The in-memory repository never needed it because it stores the `Todo` values themselves. `reconstitute` is the standard DDD answer: a constructor for repositories that skips the creation event. No business rule changed.

## Run locally

Prerequisites: Rust toolchain (cargo 1.95 tested). `python3` and `curl` for the smoke test.

```bash
cargo run                     # in-memory store, listens on 127.0.0.1:8202
PORT=9000 cargo run           # override the port
cargo test                    # value objects, aggregate, application service, SQLite and Redis repositories
```

`cargo test` runs the SQLite repository tests against `:memory:` and a temp file. The Redis repository test uses `REDIS_URL` (default `redis://localhost:6380`) under a unique prefix and passes without checking anything if Redis is not reachable.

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
../../reset_storage.sh redis todos:rust:ddd:
```

Domain events show up in the server log, for example:

```
INFO todos_ddd::todo::infrastructure::event_publisher: domain event event=TodoCompleted { id: TodoId(1) }
```

```bash
curl -s localhost:8202/todos
curl -s -X POST localhost:8202/todos -H 'content-type: application/json' -d '{"title":"Buy milk"}'
curl -s -X PATCH localhost:8202/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8202/todos/1
```

Smoke test against a fresh server:

```bash
../../smoke_test.sh http://localhost:8202
```
