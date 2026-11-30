# Todo API: Python, Clean Architecture

The Todo REST API from [API.md](../../API.md), written in Python 3.14. The server, the in-memory store, and the SQLite store use the standard library only (`http.server`, `json`, `dataclasses`, `typing.Protocol`, `threading`, `sqlite3`). The Redis store needs the `redis` package from PyPI. The code is split into the four Clean Architecture layers from [ARCHITECTURE.md](../../ARCHITECTURE.md): entities, use cases, interface adapters, and frameworks & drivers. Source imports only point inward. Storage is picked at startup: in-memory (default, resets on restart), SQLite, or Redis. Default port is 8701.

## Layout

The `todos` package sits at the project root, so `python3 -m todos` and `python3 -m unittest discover` both run from this directory with no install step.

```
clean/
  .gitignore                              ignores __pycache__/, .venv/, todos.db*
  requirements.txt                        redis (only needed for STORAGE=redis)
  todos/
    __init__.py                           package marker
    __main__.py                           frameworks & drivers: composition root, picks the repository from STORAGE, starts ThreadingHTTPServer, reads PORT
    entities/
      __init__.py                         package marker
      todo.py                             entities: Todo dataclass, title/description rules, ValidationError
    use_cases/
      __init__.py                         package marker
      ports.py                            use cases: TodoRepository port (Protocol) owned by this layer
      dto.py                              use cases: input/output DTOs, TodoNotFound
      list_todos.py                       use case: ListTodos
      get_todo.py                         use case: GetTodo
      create_todo.py                      use case: CreateTodo
      update_todo.py                      use case: UpdateTodo (partial patch)
      delete_todo.py                      use case: DeleteTodo
    adapters/
      __init__.py                         package marker
      http_handler.py                     interface adapter: HTTP controller, routing, JSON parsing, error-to-status mapping
      presenter.py                        interface adapter: TodoOutput -> JSON dict
      in_memory_repository.py             interface adapter: TodoRepository implementation over a locked dict
      sqlite_repository.py                interface adapter: TodoRepository implementation over sqlite3
      redis_repository.py                 interface adapter: TodoRepository implementation over redis-py
  tests/
    __init__.py                           package marker for unittest discovery
    test_entities.py                      unit tests for the Todo entity
    test_update_todo.py                   unit tests for the UpdateTodo use case
    test_repositories.py                  one contract test suite run against all three repositories
```

## How the architecture is applied

**Dependency direction.** Each layer imports only from layers inside it:

- `todos/entities/todo.py` imports only `dataclasses` and `datetime`. It has no knowledge of HTTP, JSON, or storage. Title trimming and the 200/2000 character limits live here (`normalize_title`, `check_description`), and `Todo.update` checks every field before changing any.
- `todos/use_cases/*` import from `entities` and from each other. Each operation is one class with an `execute` method that takes a DTO from `dto.py` and returns a `TodoOutput` or raises `ValidationError` / `TodoNotFound`.
- `todos/use_cases/ports.py` defines `TodoRepository` as a `typing.Protocol`. The use-case layer owns the interface it needs; the storage side implements it. `Protocol` gives structural typing, so `InMemoryTodoRepository` satisfies it without importing or inheriting from it.
- `todos/adapters/*` import from use cases and entities. `http_handler.py` converts JSON into `CreateTodoInput` / `UpdateTodoInput`, checks JSON types (`title` must be a string, `completed` a boolean), and maps `ValidationError` to 400 and `TodoNotFound` to 404. `presenter.py` formats `TodoOutput` as JSON with RFC 3339 UTC timestamps. `in_memory_repository.py` implements the port.
- `todos/__main__.py` is the composition root and the only module that imports concrete classes from every layer. It builds the repository, passes it to each use case, bundles them into `TodoUseCases`, and hands that to the HTTP handler.

**Concurrency.** `ThreadingHTTPServer` runs each request on its own thread. The repository guards its dict with a `threading.Lock` and stores and returns copies (`dataclasses.replace`), so two requests never mutate the same `Todo` object. `update` returns `False` if the todo was deleted after it was read, and `UpdateTodo` turns that into a 404 instead of re-inserting it.

**IDs.** `CreateTodo` validates the title and description before calling `next_id()`, so a rejected POST does not use up an id. Ids come from a counter, not from the dict size, so they are never reused after a delete.

**Swapping the web framework.** In production, FastAPI or Flask would replace `http.server`. Only `adapters/http_handler.py` and `__main__.py` would change; entities, use cases, and the repository port stay as they are.

## Storage backends

`build_repository()` in `todos/__main__.py` reads `STORAGE` and returns one of three `TodoRepository` implementations. The use cases receive it as a `TodoRepository` and cannot tell which one they got.

| `STORAGE` | Class | Library | Settings |
|---|---|---|---|
| `memory` (default) | `adapters/in_memory_repository.py` `InMemoryTodoRepository` | none | none |
| `sqlite` | `adapters/sqlite_repository.py` `SqliteTodoRepository` | `sqlite3` (stdlib) | `SQLITE_PATH`, default `todos.db` |
| `redis` | `adapters/redis_repository.py` `RedisTodoRepository` | `redis` (redis-py, PyPI) | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:python:clean:` |

Any other value exits at startup with `unknown STORAGE ...`.

**SQLite.** The adapter creates the `todos` table from [API.md](../../API.md) on startup. `_to_row` turns a `Todo` into a tuple (`completed` as 0/1, timestamps as RFC 3339 UTC text) and `_from_row` builds a `Todo` back. The port asks for an id with `next_id()` before `add()` inserts the row, so `next_id()` increments the `AUTOINCREMENT` counter SQLite keeps in `sqlite_sequence` and returns the new value; `add()` then inserts with that id. The counter only grows, so ids are not reused after a delete or a restart. `update` runs `UPDATE ... WHERE id = ?` and reports whether a row matched, so a todo deleted between read and write stays deleted. Python's `sqlite3` connection refuses use from other threads by default; the adapter opens it with `check_same_thread=False` and wraps every call in a `threading.Lock`.

**Redis.** Keys follow API.md: `next_id()` is `INCR <prefix>next_id`; `add()` writes the todo as JSON to `<prefix>todo:<id>` and adds the id to the `<prefix>ids` sorted set in one `MULTI/EXEC` pipeline; `list()` reads ids with `ZRANGE` and the bodies with `MGET`; `update()` uses `SET ... XX`, which writes only if the key exists; `delete()` removes the key and the sorted-set member together. The JSON has the same fields as the API resource. The redis-py client keeps a connection pool and is safe to share across request threads. The constructor sends `PING` so a wrong `REDIS_URL` fails at startup.

`redis` is imported only in `redis_repository.py`, and `__main__.py` imports that module inside the `STORAGE=redis` branch. Memory and SQLite runs therefore work with plain `python3` and no virtualenv. If the package is missing, `STORAGE=redis` exits with install instructions.

**Repository port unchanged.** In Python, I/O failures are raised as exceptions, so `TodoRepository` already lets a database adapter report errors without a signature change. `http_handler.py` gained a catch-all that logs the exception and returns `500 {"error": "internal error"}` instead of dropping the connection.

**Files changed to add storage:**

- added: `adapters/sqlite_repository.py`, `adapters/redis_repository.py`, `tests/test_repositories.py`, `requirements.txt`
- changed: `__main__.py` (storage selection), `.gitignore`
- also changed for the updated API contract, not for storage: `adapters/http_handler.py` (ids `0` and negative return 400; unexpected errors return 500)
- unchanged: everything in `entities/` and `use_cases/`, including `ports.py`

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. `ThreadingHTTPServer` (started in `__main__.py`) accepts the connection and creates a `TodoHandler` from `make_handler` in `adapters/http_handler.py`. `do_PATCH` calls `_dispatch("PATCH")`.
2. `_route` matches `/todos/1`, checks that `1` is an integer, reads the body with `_read_json_object`, and uses `_field` to check each JSON type. It builds `UpdateTodoInput(id=1, title=None, description=None, completed=True)`.
3. `UpdateTodo.execute` in `use_cases/update_todo.py` calls `repo.get(1)` through the `TodoRepository` port. A missing todo raises `TodoNotFound`.
4. It calls `Todo.update(now, completed=True)` in `entities/todo.py`. Title and description are `None`, so they are left as they are; `completed` becomes `True` and `updated_at` is set.
5. `repo.update(todo)` in `adapters/in_memory_repository.py` takes the lock and stores a copy in the dict. With `STORAGE=sqlite` or `redis`, the same call runs an SQL `UPDATE` or a Redis `SET ... XX` instead.
6. The use case returns `TodoOutput.from_entity(todo)`. The handler passes it to `present_todo` in `adapters/presenter.py` and `_send` writes `200` with the JSON body.

## Run locally

Prerequisites: Python 3.12 or newer (developed on 3.14). Memory and SQLite need no packages and no virtualenv. Redis needs the `redis` package in a project-local virtualenv.

```bash
cd python/clean
python3 -m todos                              # in-memory, listens on 127.0.0.1:8701
PORT=9000 python3 -m todos                    # override the port
STORAGE=sqlite python3 -m todos               # SQLite file ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db python3 -m todos
python3 -m unittest discover                  # run tests (Redis tests skip without the package)
```

Redis:

```bash
(cd ../.. && docker compose up -d)            # Redis on localhost:6380
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
STORAGE=redis .venv/bin/python -m todos       # keys under todos:python:clean:
.venv/bin/python -m unittest discover         # runs the Redis tests too
```

The server binds to `127.0.0.1` only.

```bash
curl -s localhost:8701/todos
curl -s -X POST localhost:8701/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8701/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -X DELETE -o /dev/null -w '%{http_code}\n' localhost:8701/todos/1
```

Smoke test, against a server started on an empty store. SQLite and Redis keep data between runs, so reset first (with the server stopped for SQLite):

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"
../../reset_storage.sh redis todos:python:clean:
../../smoke_test.sh http://localhost:8701
```
