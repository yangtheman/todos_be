# Todo API: TypeScript, Domain-Driven Design

A Todo REST API that implements [API.md](../../API.md) using tactical DDD patterns as described in [ARCHITECTURE.md](../../ARCHITECTURE.md). It runs on Node 24: `node:http` serves requests and Node's built-in type stripping runs the `.ts` files directly. Todos are stored in memory (default), in SQLite, or in Redis, chosen at startup with `STORAGE` (see [Storage backends](#storage-backends)). The only runtime dependency is `redis`, loaded only when `STORAGE=redis`. All code sits in one bounded context, `src/todo/`, split into `domain/`, `application/`, and `infrastructure/`. The `Todo` aggregate holds its state in `#private` fields, accepts only validated value objects, and records a domain event for each change; the application service publishes those events after saving.

## Directory tree

```
ddd/
  package.json                                     scripts: start, test, typecheck; runtime dep: redis
  tsconfig.json                                    type checking only (noEmit, erasableSyntaxOnly)
  src/
    main.ts                                        entry point: reads STORAGE, wires infrastructure to the service
    todo/                                          bounded context
      domain/todo.ts                               aggregate root: Todo
      domain/value_objects.ts                      value objects: TodoId, Title, Description
      domain/events.ts                             domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
      domain/errors.ts                             domain errors: InvalidTodo, TodoNotFound
      domain/todo_repository.ts                    repository interface (domain-owned)
      application/todo_application_service.ts      application service: load, call domain verbs, save, publish
      application/event_publisher.ts               port for publishing domain events
      infrastructure/in_memory_todo_repository.ts  repository implementation backed by a Map
      infrastructure/sqlite_todo_repository.ts     repository implementation backed by node:sqlite
      infrastructure/redis_todo_repository.ts      repository implementation backed by node-redis
      infrastructure/todo_record.ts                stored shape of a Todo; aggregate <-> record mapping
      infrastructure/logging_event_publisher.ts    event publisher: one JSON line per event on stdout
      infrastructure/http_server.ts                HTTP interface: routing, JSON checks, error -> status
  test/
    value_objects.test.ts                          value object tests
    todo.test.ts                                   aggregate tests (behavior and events)
    todo_application_service.test.ts              application service tests
    repository_contract.ts                         shared checks every TodoRepository must pass
    sqlite_todo_repository.test.ts                 SQLite repository tests (:memory: and a temp file)
    redis_todo_repository.test.ts                  Redis repository tests; skipped when Redis is unreachable
```

## How the architecture is applied

**Aggregate root.** `domain/todo.ts` keeps `id`, `title`, `description`, `completed`, timestamps, and pending events in `#private` fields. Outside code can read them through getters but cannot assign them; the test "state is not writable from outside" checks that assigning `completed` throws. State changes only through `create`, `rename`, `changeDescription`, `complete`, `reopen`, and `delete`. Each method takes value objects, not raw strings, so the aggregate never sees an invalid title. `complete` on a completed todo and `rename` to the same title do nothing and record no event.

**Value objects.** `domain/value_objects.ts` defines `TodoId`, `Title`, and `Description`. Each constructor validates its input and throws `InvalidTodo` on failure (`Title` trims and enforces 1-200 characters, `Description` max 2000, `TodoId` a positive safe integer). The value is stored in a `readonly #value` field, so once an instance exists it is valid and cannot change. `equals` compares by value.

**Domain events.** `domain/events.ts` is a discriminated union keyed on `type`. Aggregate methods append to `#events`; `pullEvents()` returns and clears them, so each event is published once. ARCHITECTURE.md lists no event for a description change, so `changeDescription` records none.

**Repository.** The interface is in `domain/todo_repository.ts` and deals in whole `Todo` aggregates and `TodoId`s (`nextId`, `findById`, `findAll`, `save`, `delete`), each returning a `Promise`. `infrastructure/in_memory_todo_repository.ts` implements it with a `Map<number, Todo>`; the SQLite and Redis implementations are described under [Storage backends](#storage-backends).

**Application service.** `application/todo_application_service.ts` has one async method per API operation. It contains no business rules; it builds value objects, loads the aggregate (`TodoNotFound` if missing), calls domain verbs, saves, then publishes. It returns a plain `TodoView`, so the HTTP layer never holds the aggregate. It depends on two interfaces, `TodoRepository` and `EventPublisher`, and `main.ts` supplies the implementations.

**Ubiquitous language.** A PATCH body is translated into verbs: `title` becomes `todo.rename(...)`, `description` becomes `todo.changeDescription(...)`, `completed: true` becomes `todo.complete()`, and `completed: false` becomes `todo.reopen()`.

**HTTP interface.** `infrastructure/http_server.ts` is the only code that knows about HTTP. It checks JSON field types (a wrong type is 400 before the domain is called) and maps `InvalidTodo` to 400 and `TodoNotFound` to 404.

**TypeScript notes.** Constructors assign dependencies to `#private` fields because constructor parameter properties are not erasable syntax and Node's type stripping rejects them. `private constructor` on `Todo` is allowed because access modifiers are type-only; it forces callers through `Todo.create`.

## Request walk-through: `PATCH /todos/1 {"completed":true}`

1. `infrastructure/http_server.ts`: the `node:http` handler reads the body, matches `/todos/1`, and checks the id is all digits (otherwise 400). `parseChanges` parses the JSON and confirms `completed` is a boolean, producing `{ completed: true }`.
2. `application/todo_application_service.ts`: `updateTodo(1, { completed: true })` builds no `Title` or `Description` because neither field was sent. `#load` wraps the id in `new TodoId(1)` (0 would throw `InvalidTodo`) and awaits `repo.findById`; a miss throws `TodoNotFound`.
3. `domain/todo.ts`: the service calls `todo.complete()`. The aggregate sets `#completed`, updates `#updatedAt`, and records `TodoCompleted`.
4. `infrastructure/in_memory_todo_repository.ts`: `#saveAndPublish` awaits `repo.save(todo)`, which stores the aggregate in the `Map`. With `STORAGE=sqlite` or `redis`, the matching repository writes a row or a JSON key instead.
5. `infrastructure/logging_event_publisher.ts`: the service passes `todo.pullEvents()` to the publisher, which prints `{"type":"TodoCompleted","todoId":1,...}`. Events are published only after the save succeeds.
6. The service returns a `TodoView`; `http_server.ts` converts it to API.md JSON (`created_at`, `updated_at` as RFC 3339) and responds 200.

## Storage backends

`src/main.ts` (`createRepository`) reads `STORAGE` and builds one repository. The SQLite and Redis implementations, and the `redis` package, are loaded with `import()` inside that function, so a memory-backed server never loads them. An unknown value prints `unknown STORAGE "..."` and exits with status 1. If Redis can't be reached after 3 retries, startup fails the same way instead of hanging.

| `STORAGE` | Repository | Library |
|---|---|---|
| `memory` (default) | `infrastructure/in_memory_todo_repository.ts` | none |
| `sqlite` | `infrastructure/sqlite_todo_repository.ts` | `node:sqlite` (`DatabaseSync`), built into Node |
| `redis` | `infrastructure/redis_todo_repository.ts` | [`redis`](https://www.npmjs.com/package/redis) (node-redis) v5 |

**Mapping the aggregate.** Both persistent repositories go through `infrastructure/todo_record.ts`. `toRecord` reads the aggregate's getters into a plain `TodoRecord` with the API resource's field names (`created_at`, `updated_at` as ISO 8601 UTC strings). `fromRecord` rebuilds the aggregate with `Todo.reconstitute` ([src/todo/domain/todo.ts](src/todo/domain/todo.ts)). `Todo.create` records `TodoCreated` and the fields are `#private`, so the domain exposes this second factory that sets the stored state, including `completed` and `updatedAt`, and records no events. It is the one domain change made for storage and adds no database code.

**SQLite.** On startup the repository runs `CREATE TABLE IF NOT EXISTS todos` with the schema from API.md. `save` is an upsert keyed on `id`; `completed` is stored as `0`/`1`. `nextId` hands out an id before the aggregate is saved, which `AUTOINCREMENT` can't do, so the repository adds the sequence table API.md allows: `todo_id_seq`, one row whose `last_id` is incremented with `UPDATE ... RETURNING`. It only grows, so ids are never reused, even after a restart. On Node 24.16 `node:sqlite` prints no experimental warning.

**Redis.** Keys follow API.md, with default prefix `todos:typescript:ddd:`. `nextId` is `INCR <prefix>next_id`. `save` writes `<prefix>todo:<id>` as the `TodoRecord` JSON and adds the id to the `<prefix>ids` sorted set (score = id) in one `MULTI`. `findAll` reads the ids with `ZRANGE` and the todos with `MGET`. `delete` removes both keys in one `MULTI`.

**Interface change.** The repository interface in `domain/todo_repository.ts` was synchronous (`findById(id): Todo | undefined`). node-redis only has an async API, so a Redis repository could not implement it. The only change to the interface is that every method now returns a `Promise` of the same type; I/O errors reach callers as rejected promises. In-memory and SQLite still do their work synchronously and return resolved promises. Because `await` spreads to every caller, these files changed only to add `async`/`await`:

- `domain/todo_repository.ts`: return types wrapped in `Promise`
- `application/todo_application_service.ts`: public methods, `#load`, and `#saveAndPublish` are `async` and await the repository. Value objects are still built before `nextId()`, and events are still published after `save` resolves
- `infrastructure/http_server.ts`: awaits the service
- `infrastructure/in_memory_todo_repository.ts`: methods are `async`

`domain/todo.ts`, `domain/value_objects.ts`, `domain/events.ts`, `domain/errors.ts`, and `application/event_publisher.ts` did not change, and nothing under `domain/` or `application/` imports `node:sqlite` or `redis`. New files: the two repositories, `todo_record.ts`, their tests, and `test/repository_contract.ts`. `main.ts` gained the `STORAGE` switch and binds to `127.0.0.1`.

## Run locally

Prerequisites: Node 24 or newer (for built-in TypeScript type stripping and `node:sqlite`). `npm install` fetches `redis` plus `typescript` and `@types/node` for type checking. The server listens on `127.0.0.1` only.

```bash
npm install
npm start                    # in-memory, listens on http://127.0.0.1:8802; domain events print to stdout
PORT=9000 npm start          # override the port
npm test                     # node --test, runs test/*.test.ts (Redis tests skip if Redis is down)
npm run typecheck            # tsc --noEmit
```

```bash
curl -s localhost:8802/todos
curl -s -X POST localhost:8802/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s localhost:8802/todos/1
curl -s -X PATCH localhost:8802/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8802/todos/1
```

SQLite and Redis:

```bash
STORAGE=sqlite npm start                              # creates ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/ddd.db npm start

(cd ../.. && docker compose up -d)                    # Redis on localhost:6380
STORAGE=redis npm start                               # keys under todos:typescript:ddd:
STORAGE=redis REDIS_URL=redis://localhost:6379 REDIS_PREFIX=dev: npm start
```

Persistent stores keep data between runs. Reset before the smoke test:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:typescript:ddd:
```

Acceptance test, against a freshly started server:

```bash
../../smoke_test.sh http://localhost:8802
```
