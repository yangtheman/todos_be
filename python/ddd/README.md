# Todo API: Python, Domain-Driven Design

The Todo REST API from [API.md](../../API.md), written in Python 3.14. The server, the in-memory store, and the SQLite store use the standard library only (`http.server`, `json`, `dataclasses`, `typing.Protocol`, `threading`, `logging`, `sqlite3`). The Redis store needs the `redis` package from PyPI. The code is organized around one bounded context, `todo`, with tactical DDD patterns from [ARCHITECTURE.md](../../ARCHITECTURE.md): a `Todo` aggregate root, frozen-dataclass value objects, domain events, a repository interface in the domain, and an application service that coordinates them. Storage is picked at startup: in-memory (default, resets on restart), SQLite, or Redis. Default port is 8702.

## Layout

The `todos` package sits at the project root, so `python3 -m todos` and `python3 -m unittest discover` both run from this directory with no install step.

```
ddd/
  .gitignore                              ignores __pycache__/, .venv/, todos.db*
  requirements.txt                        redis (only needed for STORAGE=redis)
  todos/
    __init__.py                           package marker
    __main__.py                           composition root: picks the repository from STORAGE, wires infrastructure into the application service, starts the server, reads PORT
    todo/                                 bounded context: todo
      __init__.py                         package marker
      domain/
        __init__.py                       package marker
        todo.py                           aggregate root: Todo with create/rename/change_description/complete/reopen/delete
        values.py                         value objects: TodoId, Title, Description (frozen dataclasses)
        events.py                         domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
        errors.py                         domain errors: InvalidValue, TodoNotFound
        repository.py                     repository interface (Protocol): next_id, find_by_id, find_all, save, delete
      application/
        __init__.py                       package marker
        service.py                        application service: TodoApplicationService, EditTodo command, EventPublisher port
      infrastructure/
        __init__.py                       package marker
        in_memory_repository.py           repository implementation over a locked dict
        sqlite_repository.py              repository implementation over sqlite3
        redis_repository.py               repository implementation over redis-py
        logging_event_publisher.py        EventPublisher that logs each event
        http_api.py                       HTTP interface: routing, JSON parsing, aggregate -> JSON, error-to-status mapping
  tests/
    __init__.py                           package marker for unittest discovery
    test_domain.py                        unit tests for value objects and the Todo aggregate
    test_application_service.py           unit tests for TodoApplicationService
    test_repositories.py                  one contract test suite run against all three repositories
```

## How the architecture is applied

**Aggregate root.** `Todo` in `todos/todo/domain/todo.py` keeps its state in underscore attributes and exposes it through read-only properties. Python has no true private fields, so the underscore is a convention, but there are no setters: state changes only through `create`, `rename`, `change_description`, `complete`, `reopen`, and `delete`. Each method checks whether anything changes (completing a completed todo does nothing) and updates `updated_at` only when it does.

**Value objects.** `TodoId`, `Title`, and `Description` in `values.py` are `@dataclass(frozen=True)`. Validation runs in `__post_init__`, so an invalid `Title` (blank after trimming, or over 200 characters) cannot be constructed. `Title` trims itself with `object.__setattr__`, the standard way to set a field on a frozen dataclass during construction. Frozen dataclasses compare by value, so `Title(" a ") == Title("a")`.

**Domain events.** `events.py` defines one frozen dataclass per event. Aggregate methods append events to `Todo._events`; `pull_events()` returns and clears them. `TodoApplicationService._commit` pulls events, saves the aggregate, then publishes, so events go out only after a successful save and the stored copy carries no pending events. `LoggingEventPublisher` writes each event to the `todos.events` logger. `change_description` records no event because ARCHITECTURE.md lists none for it.

**Repository.** `repository.py` defines `TodoRepository` as a `typing.Protocol` in the domain layer. It loads and saves whole `Todo` aggregates. `InMemoryTodoRepository` in `infrastructure/` implements it with a `threading.Lock` and stores and returns `copy.deepcopy` copies, so concurrent requests never share one aggregate instance. `Protocol` gives structural typing: the implementation satisfies the interface without inheriting from it.

**Application service.** `TodoApplicationService` in `application/service.py` builds value objects from raw input, loads the aggregate, calls domain verbs, saves, and publishes. It holds its own lock around each command so a load-change-save sequence is not interleaved with another one (for example, a PATCH re-saving a todo that a DELETE just removed). It also owns the `EventPublisher` port, which infrastructure implements.

**Ubiquitous language.** `edit_todo` translates the PATCH body into domain verbs: `title` becomes `todo.rename(...)`, `description` becomes `todo.change_description(...)`, `completed: true` becomes `todo.complete(...)`, and `completed: false` becomes `todo.reopen(...)`.

**Error mapping.** `http_api.py` maps `InvalidValue` to 400 and `TodoNotFound` to 404. JSON type checks (`title` must be a string, `completed` a boolean) happen in the HTTP layer because they concern the wire format, not the domain.

**Swapping the web framework.** In production, FastAPI or Flask would replace `http.server`. Only `infrastructure/http_api.py` and `__main__.py` would change; the domain and application layers stay as they are.

## Storage backends

`build_repository()` in `todos/__main__.py` reads `STORAGE` and returns one of three `TodoRepository` implementations. The application service receives it as a `TodoRepository` and cannot tell which one it got.

| `STORAGE` | Class | Library | Settings |
|---|---|---|---|
| `memory` (default) | `infrastructure/in_memory_repository.py` `InMemoryTodoRepository` | none | none |
| `sqlite` | `infrastructure/sqlite_repository.py` `SqliteTodoRepository` | `sqlite3` (stdlib) | `SQLITE_PATH`, default `todos.db` |
| `redis` | `infrastructure/redis_repository.py` `RedisTodoRepository` | `redis` (redis-py, PyPI) | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:python:ddd:` |

Any other value exits at startup with `unknown STORAGE ...`.

**Mapping the aggregate.** Both adapters flatten a `Todo` into primitives (`todo.id.value`, `todo.title.value`, `completed` as a bool or 0/1, timestamps as RFC 3339 UTC text) and rebuild it by calling the `Todo` constructor with `TodoId`, `Title`, and `Description` value objects. They do not call `Todo.create`, so loading a todo records no `TodoCreated` event; events come only from behavior the application service runs.

**SQLite.** The adapter creates the `todos` table from [API.md](../../API.md) on startup. The repository hands out an id with `next_id()` before `save()` writes the row, so `next_id()` increments the `AUTOINCREMENT` counter SQLite keeps in `sqlite_sequence` and returns the new value. The counter only grows, so ids are not reused after a delete or a restart. `save()` handles both new and changed aggregates with `INSERT ... ON CONFLICT(id) DO UPDATE`. Python's `sqlite3` connection refuses use from other threads by default; the adapter opens it with `check_same_thread=False` and wraps every call in a `threading.Lock`.

**Redis.** Keys follow API.md: `next_id()` is `INCR <prefix>next_id`; `save()` writes the aggregate as JSON to `<prefix>todo:<id>` and adds the id to the `<prefix>ids` sorted set in one `MULTI/EXEC` pipeline; `find_all()` reads ids with `ZRANGE` and bodies with `MGET`; `delete()` removes the key and the sorted-set member together. The JSON has the same fields as the API resource. The redis-py client keeps a connection pool and is safe to share across request threads. The constructor sends `PING` so a wrong `REDIS_URL` fails at startup.

`redis` is imported only in `redis_repository.py`, and `__main__.py` imports that module inside the `STORAGE=redis` branch. Memory and SQLite runs therefore work with plain `python3` and no virtualenv. If the package is missing, `STORAGE=redis` exits with install instructions.

**Repository interface unchanged.** In Python, I/O failures are raised as exceptions, so `TodoRepository` already lets a database adapter report errors without a signature change. The application service's lock still serializes each load-change-save inside one process. It does not coordinate two processes sharing one database; this demo runs one process per store. `http_api.py` gained a catch-all that logs the exception and returns `500 {"error": "internal error"}` instead of dropping the connection.

**Files changed to add storage:**

- added: `infrastructure/sqlite_repository.py`, `infrastructure/redis_repository.py`, `tests/test_repositories.py`, `requirements.txt`
- changed: `__main__.py` (storage selection), `.gitignore`
- also changed for the updated API contract, not for storage: `infrastructure/http_api.py` (ids `0` and negative return 400; unexpected errors return 500)
- unchanged: everything in `domain/` and `application/`, including `repository.py`

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. `ThreadingHTTPServer` (started in `__main__.py`) accepts the connection and creates a `TodoHandler` from `make_handler` in `infrastructure/http_api.py`. `do_PATCH` calls `_dispatch("PATCH")`.
2. `_route` matches `/todos/1`, checks that `1` is an integer, reads the body, checks JSON types with `_field`, and builds the command `EditTodo(todo_id=1, completed=True)`.
3. `TodoApplicationService.edit_todo` in `application/service.py` builds `Title` / `Description` value objects for any fields sent (none here), takes the service lock, and calls `_load(1)`, which calls `repo.find_by_id(TodoId(1))`. A missing todo raises `TodoNotFound`.
4. Because `completed` is `True`, the service calls `todo.complete(now)` in `domain/todo.py`. The aggregate sets `_completed`, updates `_updated_at`, and records `TodoCompleted`.
5. `_commit` pulls the events, calls `repo.save(todo)` in `infrastructure/in_memory_repository.py` (which stores a copy under its lock; the SQLite and Redis adapters upsert a row or write a JSON key instead), then passes the events to `LoggingEventPublisher.publish`, which logs `TodoCompleted(...)`.
6. The handler converts the aggregate with `_to_json` and `_send` writes `200` with the JSON body.

## Run locally

Prerequisites: Python 3.12 or newer (developed on 3.14). Memory and SQLite need no packages and no virtualenv. Redis needs the `redis` package in a project-local virtualenv.

```bash
cd python/ddd
python3 -m todos                              # in-memory, listens on 127.0.0.1:8702, logs domain events to stderr
PORT=9000 python3 -m todos                    # override the port
STORAGE=sqlite python3 -m todos               # SQLite file ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db python3 -m todos
python3 -m unittest discover                  # run tests (Redis tests skip without the package)
```

Redis:

```bash
(cd ../.. && docker compose up -d)            # Redis on localhost:6380
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
STORAGE=redis .venv/bin/python -m todos       # keys under todos:python:ddd:
.venv/bin/python -m unittest discover         # runs the Redis tests too
```

The server binds to `127.0.0.1` only.

```bash
curl -s localhost:8702/todos
curl -s -X POST localhost:8702/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8702/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8702/todos/1
```

Smoke test, against a server started on an empty store. SQLite and Redis keep data between runs, so reset first (with the server stopped for SQLite):

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:python:ddd:
../../smoke_test.sh http://localhost:8702
```
