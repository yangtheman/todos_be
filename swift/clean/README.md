# Todo API in Swift: Clean Architecture

The Todo REST API from [API.md](../../API.md), organized as Clean Architecture per [ARCHITECTURE.md](../../ARCHITECTURE.md), on Vapor 4 and Swift 6 with strict concurrency. Each layer is its own SwiftPM target (`Entities`, `UseCases`, `Adapters`, `App`). A target can only `import` the targets listed as its dependencies in `Package.swift`, so the compiler rejects a dependency that points outward. Storage is in-memory by default; SQLite and Redis are also available (see [Storage backends](#storage-backends)). The server listens on `127.0.0.1:9201` (override with `PORT`).

## Directory tree

```
swift/clean/
  Package.swift                                       build: one target per layer; dependency lists enforce the inward rule
  Package.resolved                                    build: pinned versions of Vapor, RediStack, and their dependencies
  .gitignore                                          ignores .build/, .swiftpm/, todos.db*
  Sources/Entities/Todo.swift                         entities: Todo struct, title/description rules, ValidationError
  Sources/UseCases/TodoRepository.swift               use cases: TodoRepository port (protocol)
  Sources/UseCases/DTOs.swift                         use cases: input DTOs, TodoOutput, TodoNotFound
  Sources/UseCases/TodoUseCases.swift                 use cases: ListTodos, GetTodo, CreateTodo, UpdateTodo, DeleteTodo
  Sources/Adapters/TodoController.swift               interface adapter: routes, id parsing, HTTP -> use-case DTOs
  Sources/Adapters/JSONBody.swift                     interface adapter: hand-rolled JSON body parsing (400s, absent vs present)
  Sources/Adapters/TodoPresenter.swift                interface adapter: TodoOutput -> JSON (snake_case, RFC 3339)
  Sources/Adapters/ErrorResponseMiddleware.swift      interface adapter: errors -> {"error": "..."} with 400/404/500
  Sources/Adapters/Persistence/InMemoryTodoRepository.swift  interface adapter: in-memory TodoRepository (actor)
  Sources/Adapters/Persistence/SQLiteTodoRepository.swift    interface adapter: SQLite TodoRepository (actor, system SQLite3)
  Sources/Adapters/Persistence/RedisTodoRepository.swift     interface adapter: Redis TodoRepository (actor, RediStack)
  Sources/App/entrypoint.swift                        frameworks & drivers: composition root, picks storage, starts Vapor
  Tests/EntitiesTests/TodoTests.swift                 tests: entity rules
  Tests/UseCasesTests/UpdateTodoTests.swift           tests: UpdateTodo use case against an in-test fake repository
  Tests/AdaptersTests/RepositoryTests.swift           tests: one contract check run against SQLite and Redis
```

## How the architecture is applied

Dependency direction, enforced by target dependencies in `Package.swift`:

| Target | Depends on | Cannot import |
|---|---|---|
| `Entities` | nothing (Foundation only) | UseCases, Adapters, Vapor, RediStack |
| `UseCases` | `Entities` | Adapters, Vapor, RediStack |
| `Adapters` | `UseCases`, `Entities`, Vapor, RediStack | App |
| `App` | `Adapters`, `UseCases`, Vapor | nothing depends on App |

Adding `import Vapor` or `import RediStack` to a file in `Sources/UseCases` fails the build, because SwiftPM only gives a target the modules it declared. Swift has no way to forbid `import SQLite3` per target, since it is a system module; it appears only in `SQLiteTodoRepository.swift`.

- **Entities** (`Sources/Entities/Todo.swift`). `Todo` is a struct with `private(set)` title and description, so they change only through `setTitle`/`setDescription`, which run the rules: title trimmed, 1-200 characters; description at most 2000. Violations throw `ValidationError`. No HTTP, JSON, or storage imports.
- **Use cases** (`Sources/UseCases/TodoUseCases.swift`). One struct per operation, each with an `execute` method that takes plain values or an input DTO and returns `TodoOutput` or throws. Each holds `any TodoRepository`, the protocol declared in `TodoRepository.swift`. Swift protocols play the role of interfaces; `any` marks a value whose concrete type is decided at runtime. Use cases are `Sendable` structs so Vapor can share them across concurrent requests without data races.
- **Adapters** (`Sources/Adapters`). The three repositories conform to the `TodoRepository` port. Each is an `actor`: Swift runs an actor's methods one at a time, so the dictionary, the SQLite handle, or the Redis pool can't be touched by two requests at once, and the compiler checks this under Swift 6 strict concurrency. `TodoController` parses the request with `JSONBody` instead of Vapor's `Content` decoding, because Vapor's decoder can't tell an absent field from a present one and its errors don't match the API's `{"error": "..."}` shape. `TodoPresenter.swift` maps `TodoOutput` to the wire format. `ErrorResponseMiddleware` replaces Vapor's default error middleware and maps `ValidationError` to 400, `TodoNotFound` to 404, and anything else to 500.
- **Frameworks & drivers** (`Sources/App/entrypoint.swift`). The only file that names every concrete type. `Storage.open` builds the repository chosen by `STORAGE`; `main` hands it to the use cases, the use cases to `TodoController`, and runs Vapor.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Vapor matches `todos.patch(":id", use: patch)` from `TodoController.boot` (`Sources/Adapters/TodoController.swift`). `ErrorResponseMiddleware` wraps the call, so any thrown error becomes a JSON error response.
2. `TodoController.patch` calls `id(req)`, which accepts only ASCII digits naming an `Int` greater than 0. `abc`, `0`, and `-1` throw `Abort(.badRequest)` → 400.
3. `JSONBody(req)` (`JSONBody.swift`) decodes the raw bytes into a `JSONValue` enum. Malformed JSON, or a body that isn't an object (`[1]`, `null`), throws 400.
4. `body.string("title")`, `body.string("description")`, and `body.bool("completed")` return `nil` for absent keys and throw 400 for wrong types, including `null`. The result is `UpdateTodoInput(title: nil, description: nil, completed: true)`.
5. `UpdateTodo.execute` (`Sources/UseCases/TodoUseCases.swift`) calls `repository.find(id: 1)`. Missing → `TodoNotFound` → 404.
6. Because `Todo` is a struct (a value type), `todo` is a local copy. The use case skips the nil fields, sets `completed = true`, and sets `updatedAt`. If a setter had thrown, the stored copy would be untouched.
7. `repository.save(todo)` stores it: a dictionary write in `InMemoryTodoRepository`, an `INSERT ... ON CONFLICT (id) DO UPDATE` in `SQLiteTodoRepository`, or a Lua script running `SET <prefix>todo:1` and `ZADD <prefix>ids` in `RedisTodoRepository`.
8. The use case returns `TodoOutput`; `TodoJSON.init` (`TodoPresenter.swift`) formats it, and Vapor writes `200` with the JSON todo.

## Storage backends

`STORAGE` is read in `Storage.open` (`Sources/App/entrypoint.swift`), the only `switch` on storage type in the program. Every branch returns `any TodoRepository`, so the use cases and controller run the same code whichever store is active.

| `STORAGE` | Type | Library | Settings |
|---|---|---|---|
| `memory` (default) | `InMemoryTodoRepository` | none | none |
| `sqlite` | `SQLiteTodoRepository` | system `SQLite3` C module (`import SQLite3`) | `SQLITE_PATH`, default `todos.db` |
| `redis` | `RedisTodoRepository` | [RediStack](https://github.com/swift-server/RediStack) 1.6 | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:swift:clean:` |

Any other value logs `unknown STORAGE "<value>"; use memory, sqlite, or redis` and exits with status 1. An unreachable Redis also fails at startup, because `RedisTodoRepository.connect` sends `PING`.

**SQLite** (`Sources/Adapters/Persistence/SQLiteTodoRepository.swift`). The actor owns one `sqlite3*` handle and creates the `todos` table from API.md on open. `completed` is stored as 0/1 and timestamps as RFC 3339 UTC text. Rows map back to `Todo` through the entity's throwing initializer, so a bad row fails loudly instead of producing an invalid entity. The port asks for an id before the todo exists (`nextId()`), so the adapter reserves one by incrementing the `todos` row in `sqlite_sequence`, the counter `AUTOINCREMENT` itself uses, inside a `BEGIN IMMEDIATE` transaction. That counter only grows, so ids are never reused, including across restarts and after deletes. `save` is an upsert on `id`.

The system `SQLite3` module is available on macOS without setup. On Linux there is no such module; you would add a `.systemLibrary` target with a `module.modulemap` linking `sqlite3` (and install `libsqlite3-dev`). For production code, [GRDB](https://github.com/groue/GRDB.swift), [SQLite.swift](https://github.com/stephencelis/SQLite.swift), or Vapor's [Fluent](https://github.com/vapor/fluent-sqlite-driver) wrap the C API with typed queries, migrations, and connection pooling.

**Redis** (`Sources/Adapters/Persistence/RedisTodoRepository.swift`). Key layout from API.md: `nextId()` runs `INCR <prefix>next_id`; `save` runs a Lua script that does `SET <prefix>todo:<id>` (the todo as API-shaped JSON) and `ZADD <prefix>ids <id> <id>` atomically; `all()` runs `ZRANGE <prefix>ids 0 -1` then `MGET`; `delete` runs `ZREM` and `DEL` in one script. RediStack returns NIO `EventLoopFuture`s; the adapter converts each reply to a `Sendable` Swift value on the event loop and awaits it with `.get()`, so non-`Sendable` RediStack types never cross into the actor.

**Port change.** The original `TodoRepository` methods were `async` but not `throws`, which an in-memory dictionary never needed. A database call can fail, so every method is now `async throws`. That is the only change to the inner layers: `Sources/UseCases/TodoRepository.swift` gained `throws`, and `Sources/UseCases/TodoUseCases.swift` gained `try` at each repository call (and `ListTodos.execute` became `throws`). `Sources/Entities` did not change.

**Files changed to add storage:**

- Added: `Sources/Adapters/Persistence/SQLiteTodoRepository.swift`, `Sources/Adapters/Persistence/RedisTodoRepository.swift`, `Tests/AdaptersTests/RepositoryTests.swift`.
- Moved: `InMemoryTodoRepository.swift` into `Sources/Adapters/Persistence/` (unchanged).
- Changed: `Sources/App/entrypoint.swift` (`Storage.open`), `Package.swift` (RediStack on `Adapters` only, `AdaptersTests` target), `.gitignore` (`todos.db*`), `TodoController.swift` (`try` on `list.execute()`), and the port change above.

## Run locally

Requires Swift 6 (tested with 6.4.2 on macOS). The first build fetches and compiles Vapor and RediStack, which takes a few minutes.

```bash
cd swift/clean
swift run App                                   # in-memory, http://127.0.0.1:9201
STORAGE=sqlite swift run App                    # writes ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db swift run App
STORAGE=redis swift run App                     # needs Redis; see below
PORT=8080 swift run App
swift test                                      # Redis tests skip themselves if localhost:6380 is closed
```

Redis comes from the repo root's `docker-compose.yml` (container `todos-redis`, port 6380):

```bash
docker compose up -d                            # from the repo root
```

Smoke test against a running server (from the repo root). Persistent stores keep data between runs, so reset them first:

```bash
./reset_storage.sh sqlite swift/clean/todos.db
./reset_storage.sh redis todos:swift:clean:
./smoke_test.sh http://localhost:9201
```

With only the Xcode Command Line Tools installed (no Xcode), the compiler doesn't find the `swift-testing` macro plugin and `@Test` fails to expand. `Package.swift` detects that toolchain and adds `-plugin-path` for the test targets; with full Xcode it adds nothing.
