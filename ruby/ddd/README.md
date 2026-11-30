# Todo API in Ruby, Domain-Driven Design

This is the Todo REST API from [API.md](../../API.md), built with Sinatra and Puma and organized with tactical DDD patterns (see [ARCHITECTURE.md](../../ARCHITECTURE.md)). All code lives in one bounded context, `lib/todo/`, split into `domain`, `application`, and `infrastructure`. The `Todo` aggregate and its value objects (`TodoId`, `Title`, `Description`) hold every business rule. `TodoApplicationService` loads aggregates, calls their methods, saves them, and publishes the domain events they recorded. Storage is in memory by default (a Hash guarded by a Mutex, reset on restart); `STORAGE=sqlite` or `STORAGE=redis` keeps data across restarts. See [Storage backends](#storage-backends). Events are written to stdout as JSON lines.

## Files

```
ddd/
  app.rb                                         entry point: picks the repository from STORAGE, wires infrastructure into the service, starts Puma
  Gemfile, Gemfile.lock                          dependencies (sinatra, puma, rackup, sqlite3, redis; minitest, rake for tests)
  Rakefile                                       `rake test` task
  .gitignore                                     ignores vendor/bundle/, .bundle/, todos.db*
  lib/todo/                                      bounded context `todo`
    domain/
      todo.rb                                    aggregate root: Todo (create, rename, change_description, complete, reopen, delete)
      todo_id.rb                                 value object: TodoId
      title.rb                                   value object: Title (trimmed, 1-200 chars)
      description.rb                             value object: Description (max 2000 chars, default "")
      events.rb                                  domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
      errors.rb                                  domain errors: ValidationError, TodoNotFound
      todo_repository.rb                         repository port: TodoRepository contract
    application/
      todo_application_service.rb                application service: load, call domain verbs, save, publish
    infrastructure/
      in_memory_todo_repository.rb               repository implementation: Hash + Mutex
      sqlite_todo_repository.rb                  repository implementation: SQLite (sqlite3 gem)
      redis_todo_repository.rb                   repository implementation: Redis (redis gem)
      logging_event_publisher.rb                 event publisher: one JSON line per event to stdout
      http_api.rb                                HTTP interface: Sinatra routes, JSON in/out, error mapping
  test/
    test_helper.rb                               adds lib/ to the load path, loads minitest
    domain/value_objects_test.rb                 Title, Description, TodoId
    domain/todo_test.rb                          aggregate behavior and recorded events
    application/todo_application_service_test.rb service against the in-memory repository and a recording publisher
    infrastructure/repository_contract.rb        shared repository tests, including a simulated restart
    infrastructure/sqlite_todo_repository_test.rb contract against a SQLite file in a temp dir
    infrastructure/redis_todo_repository_test.rb contract against Redis under a random prefix; skipped if Redis is down
```

## How the architecture is applied

**Aggregate root.** `Todo::Domain::Todo` (`lib/todo/domain/todo.rb`) is the only way to create or change a todo. `new` is private (`private_class_method :new`), so callers use `Todo.create`. There are no setters, only `attr_reader`s. State changes go through methods named the way a user describes the action: `rename`, `change_description`, `complete`, `reopen`, `delete`. Each method checks whether anything changes (completing a completed todo does nothing) and, if so, updates `updated_at` and records an event.

**Value objects.** `TodoId`, `Title`, and `Description` subclass `Data.define(:value)`. `Data` instances are frozen and compare by value, so `Title.new(" a ") == Title.new("a")`. Each class validates in `initialize` and raises `ValidationError` before calling `super`, so an invalid `Title` cannot exist. The aggregate accepts only value objects, so it never sees a raw, unvalidated string.

**Domain events.** `lib/todo/domain/events.rb` defines five immutable event types with `Data.define`. The aggregate appends them to a private `@events` list. `pull_events` returns and clears that list. The application service calls it only after `save` succeeds, then hands the events to the publisher. `LoggingEventPublisher` prints them, for example `{"event":"TodoCompleted","todo_id":1,"occurred_at":"..."}`.

**Repository.** `Todo::Domain::TodoRepository` lives in the domain and works with whole aggregates and `TodoId`s: `next_id`, `find_by_id`, `find_all`, `save`, `delete`. Ruby has no interfaces, so the port is a module whose methods raise `NotImplementedError` and document the contract. `InMemoryTodoRepository` includes it and overrides each method. Puma runs requests on several threads, so every access goes through one `Mutex`. The repository stores and returns copies (`dup`); `Todo#initialize_copy` gives each copy an empty event list, so stored aggregates never carry pending events.

**Application service.** `TodoApplicationService` (`lib/todo/application/todo_application_service.rb`) receives the repository and publisher through its constructor. It holds no business rules. It builds value objects from raw input, loads the aggregate, calls domain methods, saves, and publishes. For PATCH it translates fields into verbs: `title` becomes `rename`, `description` becomes `change_description`, `completed: true` becomes `complete`, `completed: false` becomes `reopen`. It builds every value object before calling `next_id` or loading, so invalid input changes nothing and does not use up an id.

**HTTP interface.** `HttpApi` (a modular `Sinatra::Base` app) parses the path id and JSON body, checks JSON types (`title` and `description` must be strings, `completed` must be a boolean; `null` counts as a wrong type), calls the service, and renders the aggregate as JSON. It maps `BadRequest` and `ValidationError` to 400 and `TodoNotFound` to 404. The service is injected through `initialize`; `Sinatra::Base.new` forwards its arguments there.

**Sinatra host authorization.** Sinatra 4.1+ blocks requests whose `Host` header is not on an allow list. `HttpApi` sets `permitted_hosts` to `localhost`, `127.0.0.1`, and `::1`, so curl against localhost works in any `RACK_ENV`. Other hosts get 403.

**Naming note.** The context module and the aggregate share the name `Todo` (`Todo::Domain::Todo`). Inside a class that does `include Todo::Domain`, a bare `Todo` refers to the aggregate class, so the tests write `::Todo::Infrastructure` to reach the top-level module.

## Storage backends

All three repositories include `Domain::TodoRepository` and live in `lib/todo/infrastructure/`. The choice is made in `build_repository` in `app.rb`, which reads `STORAGE` (`memory` default, `sqlite`, `redis`), `SQLITE_PATH` (default `todos.db`), `REDIS_URL` (default `redis://localhost:6380`), and `REDIS_PREFIX` (default `todos:ruby:ddd:`). Any other `STORAGE` value exits with status 1 and `unknown STORAGE "...": expected memory, sqlite, or redis`. Each branch `require`s its own repository, so the sqlite3 or redis gem is loaded only when that backend is picked. `app.rb` also binds Puma to `127.0.0.1`.

**SQLite** (`SqliteTodoRepository`, [sqlite3](https://github.com/sparklemotion/sqlite3-ruby) gem). On startup it creates the `todos` table from API.md. `to_row` unwraps the value objects into a row (`completed` as 0/1, timestamps as RFC 3339 UTC strings) and `to_aggregate` rebuilds `TodoId`, `Title`, `Description`, and the `Todo` from a row. `save` is an `INSERT ... ON CONFLICT (id) DO UPDATE`. The port hands out a `TodoId` (`next_id`) before `save`, so AUTOINCREMENT cannot assign it. Instead, `next_id` increments a one-row `todo_id_sequence` table (`INSERT ... ON CONFLICT DO UPDATE ... RETURNING last_id`). The counter never goes down, so ids are not reused after a delete or a restart. API.md allows this sequence table. Puma runs requests on several threads and the repository shares one connection, so every statement runs inside one `Mutex`.

**Redis** (`RedisTodoRepository`, [redis](https://github.com/redis/redis-rb) gem). Keys follow API.md: `next_id` is an `INCR` counter, `todo:<id>` holds the todo as JSON in the API resource shape, and `ids` is a sorted set with id as member and score. `save` runs `SET` and `ZADD` in one `MULTI`; `delete` runs `DEL` and `ZREM` in one `MULTI`. `find_all` reads ids with `ZRANGE` and the todos with one `MGET`. The constructor sends `PING`, so a wrong `REDIS_URL` fails at startup. The `Redis` client serializes calls with its own `Monitor`, so the repository adds no `Mutex`.

**Rebuilding the aggregate.** `Todo.new` is private so application code creates todos through `Todo.create`, which records `TodoCreated`. Loading a stored todo is not a creation and must not record that event, so the domain also exposes `Todo.reconstitute` ([lib/todo/domain/todo.rb](lib/todo/domain/todo.rb)), which rebuilds an aggregate from stored state with no pending events. Both persistent repositories call it. This is the one domain change made for storage; it adds no database code to the domain. The in-memory repository doesn't need it because it stores `dup` copies.

**Port unchanged.** Ruby reports I/O failures by raising, and `TodoRepository` methods can already raise, so the port did not change. A database error propagates to `HttpApi`'s `error StandardError` handler and becomes a 500; the service publishes no events for a failed save.

**Files changed to add storage:**
- added `lib/todo/infrastructure/sqlite_todo_repository.rb`, `lib/todo/infrastructure/redis_todo_repository.rb`, `test/infrastructure/*`
- changed `app.rb` (backend choice, bind to `127.0.0.1`), `Gemfile`, `Gemfile.lock`, `.gitignore`
- unchanged: everything in `lib/todo/domain/` and `lib/todo/application/`, plus `http_api.rb`

## Request walkthrough: `PATCH /todos/1 {"completed":true}`

1. Puma receives the request and passes it to the Rack app built in `app.rb`.
2. `HttpApi`'s `patch "/todos/:id"` route (`lib/todo/infrastructure/http_api.rb`) runs. `todo_id` checks that `"1"` matches `/\A[1-9]\d*\z/` and converts it to `1`. `json_body` parses the body and checks it is a JSON object. `field(body, "completed", TrueClass, FalseClass)` returns `true`; `title` and `description` are absent, so they are `nil`.
3. The route calls `@service.update_todo(1, title: nil, description: nil, completed: true)`.
4. `TodoApplicationService#update_todo` builds `TodoId.new(1)`. It skips `Title` and `Description` because they were not given.
5. `fetch_todo` calls `InMemoryTodoRepository#find_by_id`, which locks the mutex and returns a copy of the aggregate, or `nil`, which raises `TodoNotFound` (404).
6. Because `completed` is `true`, the service calls `todo.complete`. `Todo#complete` returns early if the todo is already completed. Otherwise it sets `@completed = true`, updates `updated_at`, and records `TodoCompleted`.
7. `save_and_publish` calls `@repository.save(todo)`, which locks the mutex and stores a copy without pending events. It then calls `todo.pull_events` and passes the list to `LoggingEventPublisher#publish`, which prints one JSON line per event.
8. The route renders the aggregate with `render` (value objects unwrapped, timestamps as RFC 3339 UTC). Sinatra sends it with status 200 and `content-type: application/json`.

## Running locally

Prerequisites: Ruby 4.0 and Bundler 4.

```bash
cd ruby/ddd
bundle config set --local path vendor/bundle   # install gems into this folder, not globally
bundle install
bundle exec ruby app.rb                        # in-memory, listens on 127.0.0.1:8402
PORT=9000 bundle exec ruby app.rb              # override the port
STORAGE=sqlite bundle exec ruby app.rb         # SQLite file ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db bundle exec ruby app.rb
STORAGE=redis bundle exec ruby app.rb          # needs Redis: run `docker compose up -d` in the repo root first
```

Tests:

```bash
bundle exec rake test                          # Redis tests are skipped if REDIS_URL is unreachable
```

curl examples:

```bash
curl -s localhost:8402/todos
curl -s -X POST localhost:8402/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s localhost:8402/todos/1
curl -s -X PATCH localhost:8402/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:8402/todos/1
```

Smoke test (needs an empty store; SQLite and Redis keep data between runs, so reset first):

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"      # before STORAGE=sqlite
../../reset_storage.sh redis todos:ruby:ddd:       # before STORAGE=redis
../../smoke_test.sh http://localhost:8402
```
