# Todo API in Swift: Domain-Driven Design

The Todo REST API from [API.md](../../API.md), organized with tactical DDD per [ARCHITECTURE.md](../../ARCHITECTURE.md), on Vapor 4 and Swift 6 with strict concurrency. One bounded context, `todo`, is split into SwiftPM targets: `TodoDomain` (aggregate, value objects, events, repository protocol), `TodoApplication` (application service), `TodoInfrastructure` (HTTP, persistence, event publishing), and `App` (composition root). The domain target has no dependencies at all. Storage is in-memory by default; SQLite and Redis are also available (see [Storage backends](#storage-backends)). The server listens on `127.0.0.1:9202` (override with `PORT`).

## Directory tree

```
swift/ddd/
  Package.swift                                              build: domain <- application <- infrastructure <- App
  Package.resolved                                           build: pinned versions of Vapor, RediStack, and their dependencies
  .gitignore                                                 ignores .build/, .swiftpm/, todos.db*
  Sources/TodoDomain/Todo.swift                              domain: Todo aggregate root (create, rename, changeDescription, complete, reopen)
  Sources/TodoDomain/ValueObjects.swift                      domain: value objects TodoId, Title, Description (throwing initializers)
  Sources/TodoDomain/TodoEvent.swift                         domain: domain events (created, renamed, completed, reopened, deleted)
  Sources/TodoDomain/DomainError.swift                       domain: rule violations
  Sources/TodoDomain/TodoRepository.swift                    domain: repository protocol for whole aggregates
  Sources/TodoApplication/TodoApplicationService.swift       application: TodoApplicationService, TodoChanges, EventPublisher port, TodoNotFound
  Sources/TodoInfrastructure/TodoController.swift            infrastructure (HTTP): routes, id parsing, calls the application service
  Sources/TodoInfrastructure/JSONBody.swift                  infrastructure (HTTP): hand-rolled JSON body parsing (400s, absent vs present)
  Sources/TodoInfrastructure/TodoJSON.swift                  infrastructure (HTTP): aggregate -> JSON (snake_case, RFC 3339)
  Sources/TodoInfrastructure/ErrorResponseMiddleware.swift   infrastructure (HTTP): errors -> {"error": "..."} with 400/404/500
  Sources/TodoInfrastructure/LoggingEventPublisher.swift     infrastructure: EventPublisher that logs domain events
  Sources/TodoInfrastructure/Persistence/InMemoryTodoRepository.swift  infrastructure (persistence): in-memory repository (actor)
  Sources/TodoInfrastructure/Persistence/SQLiteTodoRepository.swift    infrastructure (persistence): SQLite repository (actor, system SQLite3)
  Sources/TodoInfrastructure/Persistence/RedisTodoRepository.swift     infrastructure (persistence): Redis repository (actor, RediStack)
  Sources/App/entrypoint.swift                               composition root: picks storage, wires service, starts Vapor
  Tests/TodoDomainTests/ValueObjectTests.swift               tests: value object validation
  Tests/TodoDomainTests/TodoTests.swift                      tests: aggregate behavior and recorded events
  Tests/TodoApplicationTests/TodoApplicationServiceTests.swift  tests: application service with fake repository and publisher
  Tests/TodoInfrastructureTests/RepositoryTests.swift        tests: one contract check run against SQLite and Redis
```

## How the architecture is applied

- **Aggregate root** (`Sources/TodoDomain/Todo.swift`). `Todo` is a struct whose stored properties are all `let` or `private(set)`, so code outside the type can read state but not assign it. State changes only through `create`, `rename(to:)`, `changeDescription(to:)`, `complete()`, and `reopen()`. Each takes value objects, not raw strings, and records a `TodoEvent` in `pendingEvents` when something actually changed (`complete()` on a completed todo records nothing). `reconstitute(...)` rebuilds a stored todo for repositories without recording events.
- **Value objects** (`Sources/TodoDomain/ValueObjects.swift`). `TodoId`, `Title`, and `Description` are immutable structs whose `init` `throws` a `DomainError` on bad input: `TodoId` requires > 0, `Title` trims and requires 1-200 characters, `Description` allows at most 2000. Because the only way to get a `Title` is through that initializer, an invalid title can't exist anywhere in the program. They are `Equatable`, so two titles with the same text are equal.
- **Domain events** (`Sources/TodoDomain/TodoEvent.swift`). A Swift `enum` with associated values, one case per fact: `created`, `renamed`, `completed`, `reopened`, `deleted`. The aggregate records them; `pullEvents()` hands them over and clears the list.
- **Repository** (`Sources/TodoDomain/TodoRepository.swift`). A protocol in the domain target that works in whole aggregates: `nextId`, `findById`, `findAll`, `save`, `delete`. Implementations live in `Sources/TodoInfrastructure/Persistence/`. Each is an `actor`, which runs its methods one at a time, so concurrent requests can't race on shared state; Swift 6 checks this at compile time.
- **Application service** (`Sources/TodoApplication/TodoApplicationService.swift`). Loads an aggregate, builds value objects from raw input, calls domain verbs, saves, then publishes the pulled events through the `EventPublisher` protocol. It holds no business rules. `update` translates a partial patch into verbs: `title` → `rename`, `description` → `changeDescription`, `completed: true` → `complete()`, `completed: false` → `reopen()`.
- **Infrastructure** (`Sources/TodoInfrastructure`). HTTP (`TodoController`, `JSONBody`, `TodoJSON`, `ErrorResponseMiddleware`), persistence, and `LoggingEventPublisher`, which writes events to the Vapor logger. `JSONBody` replaces Vapor's `Content` decoding, which can't tell an absent field from a present one and returns errors in a different shape.
- **Target boundaries** (`Package.swift`). `TodoDomain` has no dependencies; `TodoApplication` depends only on `TodoDomain`; only `TodoInfrastructure` and `App` depend on Vapor, and only `TodoInfrastructure` depends on RediStack. An `import Vapor` in the domain fails to compile.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Vapor matches `todos.patch(":id", use: update)` from `TodoController.boot` (`Sources/TodoInfrastructure/TodoController.swift`). `ErrorResponseMiddleware` wraps the call and turns thrown errors into JSON responses.
2. `TodoController.update` calls `id(req)`, which accepts only ASCII digits naming an `Int` greater than 0; `abc`, `0`, and `-1` → 400.
3. `JSONBody(req)` (`JSONBody.swift`) decodes the raw bytes into a `JSONValue` enum. Malformed JSON or a non-object body (`[1]`, `null`) → 400. Typed accessors return `nil` for absent keys and throw 400 for wrong types, including `null`. The controller builds `TodoChanges(title: nil, description: nil, completed: true)`.
4. `TodoApplicationService.update` (`Sources/TodoApplication/TodoApplicationService.swift`) calls `load(1)`, which builds a `TodoId` and calls `repository.findById`. Missing → `TodoNotFound` → 404.
5. With no title or description to convert, it calls `todo.complete()` (`Sources/TodoDomain/Todo.swift`). The aggregate sets `isCompleted`, bumps `updatedAt`, and appends `.completed(id, at:)` to `pendingEvents`.
6. `commit` pulls the events, calls `repository.save(todo)`, and only after the save succeeds calls `events.publish`. Storage: a dictionary write (memory), `INSERT ... ON CONFLICT (id) DO UPDATE` (SQLite), or a Lua script running `SET <prefix>todo:1` and `ZADD <prefix>ids` (Redis).
7. `LoggingEventPublisher` logs `domain event: completed(...)`.
8. The controller wraps the returned aggregate in `TodoJSON` (`TodoJSON.swift`) and Vapor writes `200` with the JSON todo.

## Storage backends

`STORAGE` is read in `Storage.open` (`Sources/App/entrypoint.swift`), the only `switch` on storage type in the program. Every branch returns `any TodoRepository` (the domain protocol), so the application service and controller run the same code whichever store is active.

| `STORAGE` | Type | Library | Settings |
|---|---|---|---|
| `memory` (default) | `InMemoryTodoRepository` | none | none |
| `sqlite` | `SQLiteTodoRepository` | system `SQLite3` C module (`import SQLite3`) | `SQLITE_PATH`, default `todos.db` |
| `redis` | `RedisTodoRepository` | [RediStack](https://github.com/swift-server/RediStack) 1.6 | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:swift:ddd:` |

Any other value logs `unknown STORAGE "<value>"; use memory, sqlite, or redis` and exits with status 1. An unreachable Redis also fails at startup, because `RedisTodoRepository.connect` sends `PING`.

**SQLite** (`Sources/TodoInfrastructure/Persistence/SQLiteTodoRepository.swift`). The actor owns one `sqlite3*` handle and creates the `todos` table from API.md on open. The aggregate maps to a row by unwrapping value objects (`todo.title.value`, `todo.isCompleted ? 1 : 0`, RFC 3339 UTC text for timestamps). Loading goes the other way: each column passes through `TodoId(...)`, `Title(...)`, `Description(...)`, then `Todo.reconstitute`, so a corrupt row throws instead of yielding an invalid aggregate. `nextId()` reserves an id by incrementing the `todos` row in `sqlite_sequence`, the counter `AUTOINCREMENT` uses, inside `BEGIN IMMEDIATE`. That counter only grows, so ids are never reused, including across restarts. `save` is an upsert on `id`.

The system `SQLite3` module is available on macOS without setup. On Linux there is no such module; you would add a `.systemLibrary` target with a `module.modulemap` linking `sqlite3` (and install `libsqlite3-dev`). For production code, [GRDB](https://github.com/groue/GRDB.swift), [SQLite.swift](https://github.com/stephencelis/SQLite.swift), or Vapor's [Fluent](https://github.com/vapor/fluent-sqlite-driver) wrap the C API with typed queries, migrations, and connection pooling.

**Redis** (`Sources/TodoInfrastructure/Persistence/RedisTodoRepository.swift`). Key layout from API.md: `nextId()` runs `INCR <prefix>next_id`; `save` runs a Lua script that does `SET <prefix>todo:<id>` (API-shaped JSON) and `ZADD <prefix>ids <id> <id>` atomically; `findAll()` runs `ZRANGE <prefix>ids 0 -1` then `MGET`; `delete` runs `ZREM` and `DEL` in one script. JSON is decoded into a private `Record` struct and then through the value objects and `Todo.reconstitute`. RediStack returns NIO `EventLoopFuture`s; the adapter converts each reply to a `Sendable` value on the event loop and awaits it with `.get()`.

**Domain changes, and why.** Two, both in `TodoDomain`:

1. `TodoRepository` methods changed from `async` to `async throws`. An in-memory dictionary can't fail; a database can. `TodoApplicationService.swift` gained `try` at each repository call (and `list()` became `throws`); its logic did not change.
2. `Todo.reconstitute(...)` was added. The aggregate has a private initializer and no setters, so the in-memory repository never needed one (it stored the struct itself). A repository that reads rows needs a way to rebuild a completed todo with its stored timestamps, without recording a `created` event. `reconstitute` does that and nothing else.

Value objects, events, and the aggregate's behavior methods did not change.

**Files changed to add storage:**

- Added: `Sources/TodoInfrastructure/Persistence/SQLiteTodoRepository.swift`, `Sources/TodoInfrastructure/Persistence/RedisTodoRepository.swift`, `Tests/TodoInfrastructureTests/RepositoryTests.swift`.
- Moved: `InMemoryTodoRepository.swift` into `Sources/TodoInfrastructure/Persistence/` (unchanged).
- Changed: `Sources/App/entrypoint.swift` (`Storage.open`), `Package.swift` (RediStack on `TodoInfrastructure` only, `TodoInfrastructureTests` target), `.gitignore` (`todos.db*`), `TodoController.swift` (`try` on `service.list()`), and the domain changes above.

## Run locally

Requires Swift 6 (tested with 6.4.2 on macOS). The first build fetches and compiles Vapor and RediStack, which takes a few minutes.

```bash
cd swift/ddd
swift run App                                   # in-memory, http://127.0.0.1:9202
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
./reset_storage.sh sqlite swift/ddd/todos.db
./reset_storage.sh redis todos:swift:ddd:
./smoke_test.sh http://localhost:9202
```

With only the Xcode Command Line Tools installed (no Xcode), the compiler doesn't find the `swift-testing` macro plugin and `@Test` fails to expand. `Package.swift` detects that toolchain and adds `-plugin-path` for the test targets; with full Xcode it adds nothing.
