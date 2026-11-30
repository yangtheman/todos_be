# Todo API: TypeScript, Clean Architecture

A Todo REST API that implements [API.md](../../API.md) using Clean Architecture as described in [ARCHITECTURE.md](../../ARCHITECTURE.md). It runs on Node 24: `node:http` serves requests and Node's built-in type stripping runs the `.ts` files directly. Todos are stored in memory (default), in SQLite, or in Redis, chosen at startup with `STORAGE` (see [Storage backends](#storage-backends)). The only runtime dependency is `redis`, loaded only when `STORAGE=redis`. Code is split into four layers (entities, use cases, interface adapters, frameworks), and every import points toward the entities.

## Directory tree

```
clean/
  package.json                                     scripts: start, test, typecheck; runtime dep: redis
  tsconfig.json                                    type checking only (noEmit, erasableSyntaxOnly)
  src/
    entities/todo.ts                               entity: Todo, title/description rules, ValidationError
    usecases/todo_repository.ts                    use-case layer: TodoRepository port (interface)
    usecases/dto.ts                                use-case layer: input/output DTOs, NotFoundError
    usecases/list_todos.ts                         use case: ListTodos
    usecases/get_todo.ts                           use case: GetTodo
    usecases/create_todo.ts                        use case: CreateTodo
    usecases/update_todo.ts                        use case: UpdateTodo (partial patch)
    usecases/delete_todo.ts                        use case: DeleteTodo
    adapters/persistence/in_memory_todo_repository.ts  adapter: implements TodoRepository with a Map
    adapters/persistence/sqlite_todo_repository.ts     adapter: implements TodoRepository with node:sqlite
    adapters/persistence/redis_todo_repository.ts      adapter: implements TodoRepository with node-redis
    adapters/http/todo_controller.ts               adapter: HTTP input -> DTOs, errors -> status codes
    adapters/http/todo_presenter.ts                adapter: output DTO -> API.md JSON (snake_case)
    frameworks/http_server.ts                      framework: node:http server and routing
    main.ts                                        composition root: reads STORAGE, builds and wires everything
  test/
    todo.test.ts                                   entity tests
    update_todo.test.ts                            UpdateTodo use case tests
    create_todo.test.ts                            CreateTodo use case test (rejected input draws no id)
    repository_contract.ts                         shared checks every TodoRepository adapter must pass
    sqlite_todo_repository.test.ts                 SQLite adapter tests (:memory: and a temp file)
    redis_todo_repository.test.ts                  Redis adapter tests; skipped when Redis is unreachable
```

## How the architecture is applied

**Dependency direction.** Each layer imports only from layers inside it:

- `src/entities/todo.ts` imports nothing. It has no knowledge of HTTP, JSON, or storage. Title trimming, the 1-200 character limit, and the 2000 character description limit live here. `Todo.update` validates every field before assigning any, so a rejected patch leaves the entity unchanged.
- `src/usecases/*` import from `entities/` and from each other. The `TodoRepository` interface is in `usecases/todo_repository.ts` because the use cases need it; the use-case layer owns the port, and the storage code conforms to it. This is the dependency inversion step: storage depends on the use cases, not the reverse.
- `src/adapters/*` import from `usecases/` and `entities/`. `InMemoryTodoRepository`, `SqliteTodoRepository`, and `RedisTodoRepository` implement the port. `TodoController` checks JSON field types, builds DTOs such as `UpdateTodoInput`, and maps `ValidationError` to 400 and `NotFoundError` to 404. `todo_presenter.ts` turns `Date` fields into RFC 3339 strings and renames them to `created_at` / `updated_at`.
- `src/frameworks/http_server.ts` imports only the controller's types. It reads the body as a string, picks a controller method by path and method, and writes the JSON response.
- `src/main.ts` is the only file that imports concrete classes from every layer. It reads `STORAGE` and picks the `TodoRepository` implementation.

**One use case per operation.** `ListTodos`, `GetTodo`, `CreateTodo`, `UpdateTodo`, and `DeleteTodo` each have one async `execute` method that takes plain data and resolves to a `TodoOutput` DTO or rejects with a domain error. Use cases never return the `Todo` entity itself, so adapters cannot mutate it.

**Ids.** `Todo.create` takes an id source (`() => number`) and calls it only after validation passes. `repo.nextId()` is async, so `CreateTodo` cannot pass it in directly. Instead it calls `Todo.create` once with a placeholder id to run validation, then awaits `nextId()` and builds the real entity. Rejected POSTs therefore do not consume ids, which the smoke test checks with "ids never reused".

**TypeScript notes.** Dependencies are held in `#private` fields assigned in the constructor, because constructor parameter properties (`constructor(private repo)`) are not erasable syntax and Node's type stripping rejects them. Type-only imports use `import type` so stripping can delete them without changing runtime behavior.

## Request walk-through: `PATCH /todos/1 {"completed":true}`

1. `frameworks/http_server.ts`: the `node:http` handler reads the body into a string, normalizes the path to `/todos/1`, matches `^/todos/([^/]+)$`, and calls `controller.update("1", '{"completed":true}')`.
2. `adapters/http/todo_controller.ts`: `parseId` accepts `"1"` (positive integer, else 400). `parseObject` parses the JSON (malformed or non-object, 400). `optionalField` confirms `completed` is a boolean (`"yes"` would be 400). The result is `UpdateTodoInput { id: 1, completed: true }`.
3. `usecases/update_todo.ts`: `UpdateTodo.execute` awaits `repo.findById(1)` through the `TodoRepository` port; `undefined` becomes `NotFoundError`.
4. `entities/todo.ts`: `todo.update({ completed: true }, now)` validates any title/description in the patch, then sets `completed` and `updatedAt`.
5. `usecases/update_todo.ts`: awaits `repo.save(todo)` and returns `toOutput(todo)`.
6. `adapters/persistence/in_memory_todo_repository.ts`: `save` stores the entity in the `Map` under its id. With `STORAGE=sqlite` or `redis`, the matching adapter writes a row or a JSON key instead.
7. `adapters/http/todo_presenter.ts`: `presentTodo` turns the DTO into `{id, title, description, completed, created_at, updated_at}`. The controller returns `{ status: 200, body }`.
8. `frameworks/http_server.ts`: `send` writes status 200 with `content-type: application/json`.

## Storage backends

`src/main.ts` (`createRepository`) reads `STORAGE` and builds one repository. The SQLite and Redis adapters, and the `redis` package, are loaded with `import()` inside that function, so a memory-backed server never loads them. An unknown value prints `unknown STORAGE "..."` and exits with status 1. If Redis can't be reached after 3 retries, startup fails the same way instead of hanging.

| `STORAGE` | Adapter | Library |
|---|---|---|
| `memory` (default) | `adapters/persistence/in_memory_todo_repository.ts` | none |
| `sqlite` | `adapters/persistence/sqlite_todo_repository.ts` | `node:sqlite` (`DatabaseSync`), built into Node |
| `redis` | `adapters/persistence/redis_todo_repository.ts` | [`redis`](https://www.npmjs.com/package/redis) (node-redis) v5 |

**SQLite.** On startup the adapter runs `CREATE TABLE IF NOT EXISTS todos` with the schema from API.md. `save` is an upsert keyed on `id`. Entity fields map to columns one to one: `completed` becomes `0`/`1`, and `createdAt`/`updatedAt` become ISO 8601 UTC strings (`toISOString()`). The port hands out an id (`nextId`) before the row exists, which `AUTOINCREMENT` can't do, so the adapter adds the sequence table API.md allows: `todo_id_seq`, one row whose `last_id` is incremented with `UPDATE ... RETURNING`. It only grows, so ids are never reused, even after a restart. Rows are turned back into entities with `Todo.create` (id, title, description, `createdAt`) followed by `todo.update({ completed }, updatedAt)`, because the entity has no other public way to set those fields. On Node 24.16 `node:sqlite` prints no experimental warning.

**Redis.** Keys follow API.md, with default prefix `todos:typescript:clean:`. `nextId` is `INCR <prefix>next_id`. `save` writes `<prefix>todo:<id>` as JSON in the API resource shape (`created_at`, `updated_at`) and adds the id to the `<prefix>ids` sorted set (score = id) in one `MULTI`. `findAll` reads the ids with `ZRANGE` and the todos with `MGET`. `delete` removes both keys in one `MULTI` and returns whether the JSON key existed. JSON is turned back into an entity the same way as a SQLite row.

**Interface change.** The port in `usecases/todo_repository.ts` was synchronous (`findById(id): Todo | undefined`). node-redis only has an async API, so a Redis adapter could not implement it. The only change to the port is that every method now returns a `Promise` of the same type; I/O errors reach callers as rejected promises. In-memory and SQLite still do their work synchronously and return resolved promises. Because `await` spreads to every caller, these files changed only to add `async`/`await`:

- `usecases/todo_repository.ts`: return types wrapped in `Promise`
- `usecases/{list,get,create,update,delete}_todo.ts`: `execute` is `async` and awaits the repository. `create_todo.ts` also validates before awaiting `nextId()` (see Ids above)
- `adapters/http/todo_controller.ts`, `frameworks/http_server.ts`: await the use cases
- `adapters/persistence/in_memory_todo_repository.ts`: methods are `async`

`entities/todo.ts` and `usecases/dto.ts` did not change, and no file under `entities/` or `usecases/` imports `node:sqlite` or `redis`. New files: the two adapters, their tests, and `test/repository_contract.ts`. `main.ts` gained the `STORAGE` switch and binds to `127.0.0.1`.

## Run locally

Prerequisites: Node 24 or newer (for built-in TypeScript type stripping and `node:sqlite`). `npm install` fetches `redis` plus `typescript` and `@types/node` for type checking. The server listens on `127.0.0.1` only.

```bash
npm install
npm start                    # in-memory, listens on http://127.0.0.1:8801
PORT=9000 npm start          # override the port
npm test                     # node --test, runs test/*.test.ts (Redis tests skip if Redis is down)
npm run typecheck            # tsc --noEmit
```

```bash
curl -s localhost:8801/todos
curl -s -X POST localhost:8801/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s localhost:8801/todos/1
curl -s -X PATCH localhost:8801/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8801/todos/1
```

SQLite and Redis:

```bash
STORAGE=sqlite npm start                              # creates ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/clean.db npm start

(cd ../.. && docker compose up -d)                    # Redis on localhost:6380
STORAGE=redis npm start                               # keys under todos:typescript:clean:
STORAGE=redis REDIS_URL=redis://localhost:6379 REDIS_PREFIX=dev: npm start
```

Persistent stores keep data between runs. Reset before the smoke test:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:typescript:clean:
```

Acceptance test, against a freshly started server:

```bash
../../smoke_test.sh http://localhost:8801
```
