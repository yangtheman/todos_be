# Todo API in Ruby, Clean Architecture

This is the Todo REST API from [API.md](../../API.md), built with Sinatra and Puma and organized as Clean Architecture layers (see [ARCHITECTURE.md](../../ARCHITECTURE.md)). Code under `lib/` is split into `entities`, `use_cases`, and `adapters`, and `require` statements only point inward: adapters load use cases and entities, use cases load entities, entities load nothing. `app.rb` is the composition root. It is the only file that names every concrete class. Storage is in memory by default (a Hash guarded by a Mutex, reset on restart); `STORAGE=sqlite` or `STORAGE=redis` keeps data across restarts. See [Storage backends](#storage-backends).

## Files

```
clean/
  app.rb                                         frameworks & drivers: composition root, starts Puma
  Gemfile, Gemfile.lock                          dependencies (sinatra, puma, rackup, sqlite3, redis; minitest, rake for tests)
  Rakefile                                       `rake test` task
  .gitignore                                     ignores vendor/bundle/, .bundle/, todos.db*
  lib/
    entities/
      todo.rb                                    entity: Todo + title/description rules, ValidationError
    use_cases/
      todo_repository.rb                         port: TodoRepository contract owned by the use cases
      dto.rb                                     output DTO (TodoOutput) and TodoNotFound error
      list_todos.rb                              use case: ListTodos
      get_todo.rb                                use case: GetTodo + input DTO
      create_todo.rb                             use case: CreateTodo + input DTO
      update_todo.rb                             use case: UpdateTodo + input DTO (partial patch)
      delete_todo.rb                             use case: DeleteTodo + input DTO
    adapters/
      http/todos_controller.rb                   interface adapter: Sinatra routes, HTTP <-> DTO, error mapping
      presenters/todo_presenter.rb               interface adapter: output DTO -> JSON
      repositories/in_memory_todo_repository.rb  interface adapter: implements TodoRepository with Hash + Mutex
      repositories/sqlite_todo_repository.rb     interface adapter: implements TodoRepository with SQLite (sqlite3 gem)
      repositories/redis_todo_repository.rb      interface adapter: implements TodoRepository with Redis (redis gem)
  test/
    test_helper.rb                               adds lib/ to the load path, loads minitest
    entities/todo_test.rb                        entity rules
    use_cases/update_todo_test.rb                UpdateTodo and CreateTodo against the in-memory repository
    adapters/repository_contract.rb              shared repository tests, including a simulated restart
    adapters/sqlite_todo_repository_test.rb      contract against a SQLite file in a temp dir
    adapters/redis_todo_repository_test.rb       contract against Redis under a random prefix; skipped if Redis is down
```

## How the architecture is applied

**Dependency direction.** Each file `require`s only files from its own layer or a layer further in:

- `lib/entities/todo.rb` requires nothing. It has no knowledge of HTTP, JSON, Sinatra, or storage. Timestamps arrive as `Time` arguments.
- `lib/use_cases/*.rb` require `entities/todo` and each other. No use case mentions Sinatra, JSON, or a Hash store.
- `lib/adapters/**` require use cases and entities. The controller builds use-case input DTOs; the presenter reads output DTOs.
- `app.rb` requires the adapters and wires them up.

**Entity.** `Entities::Todo` holds the enterprise rules: title is required, trimmed, 1-200 characters; description is at most 2000 characters. `Todo#update` validates every given field before assigning any of them, so a rejected update leaves the entity unchanged.

**Use cases and DTOs.** There is one class per operation (`ListTodos`, `GetTodo`, `CreateTodo`, `UpdateTodo`, `DeleteTodo`). Each exposes `call(input)`, takes an `Input` built with `Data.define`, and returns a `TodoOutput` (also `Data.define`) or raises a domain error (`Entities::ValidationError`, `UseCases::TodoNotFound`). Returning `TodoOutput` instead of the entity keeps outer layers from calling entity methods.

**The port.** Ruby has no interfaces, so `UseCases::TodoRepository` (`lib/use_cases/todo_repository.rb`) is a module whose methods (`next_id`, `all`, `find`, `save`, `delete`) raise `NotImplementedError` and document the contract. The port lives in the use-case layer because the use cases are the code that needs it. `Adapters::Repositories::InMemoryTodoRepository` includes the module and overrides each method. Each use case receives its repository through its constructor, so tests and `app.rb` choose the implementation.

**Adapters.**
- `TodosController` (a modular `Sinatra::Base` app) parses the path id and JSON body, checks JSON types (`title` and `description` must be strings, `completed` must be a boolean; `null` counts as a wrong type), builds an input DTO, calls the use case, and maps errors to status codes: `BadRequest` and `ValidationError` to 400, `TodoNotFound` to 404. It receives its five use cases through `initialize`; `Sinatra::Base.new` forwards its arguments there.
- `TodoPresenter` turns a `TodoOutput` into the API.md JSON shape, formatting timestamps as RFC 3339 UTC.
- `InMemoryTodoRepository` keeps todos in a Hash. Puma runs requests on several threads, so every read and write goes through one `Mutex`. It stores and returns copies (`dup`), so a use case that changes a todo and then fails does not leave a half-changed record in the store.

**Composition root.** `app.rb` builds one repository (chosen by `STORAGE`), passes it to all five use cases, passes the use cases to the controller, and starts Puma through `Rackup::Handler` on `127.0.0.1`.

**Sinatra host authorization.** Sinatra 4.1+ blocks requests whose `Host` header is not on an allow list. The controller sets `permitted_hosts` to `localhost`, `127.0.0.1`, and `::1`, so curl against localhost works in any `RACK_ENV`. Other hosts get 403.

## Storage backends

All three repositories include `UseCases::TodoRepository` and live in `lib/adapters/repositories/`. The choice is made in `build_repository` in `app.rb`, which reads `STORAGE` (`memory` default, `sqlite`, `redis`), `SQLITE_PATH` (default `todos.db`), `REDIS_URL` (default `redis://localhost:6380`), and `REDIS_PREFIX` (default `todos:ruby:clean:`). Any other `STORAGE` value exits with status 1 and `unknown STORAGE "...": expected memory, sqlite, or redis`. Each branch `require`s its own adapter, so the sqlite3 or redis gem is loaded only when that backend is picked.

**SQLite** (`SqliteTodoRepository`, [sqlite3](https://github.com/sparklemotion/sqlite3-ruby) gem). On startup it creates the `todos` table from API.md. `to_row` turns an `Entities::Todo` into a row (`completed` as 0/1, timestamps as RFC 3339 UTC strings) and `to_entity` turns a row back into an entity. `save` is an `INSERT ... ON CONFLICT (id) DO UPDATE`. The port asks for an id (`next_id`) before `save`, so AUTOINCREMENT cannot assign it. Instead, `next_id` increments a one-row `todo_id_sequence` table (`INSERT ... ON CONFLICT DO UPDATE ... RETURNING last_id`). The counter never goes down, so ids are not reused after a delete or a restart. API.md allows this sequence table. Puma runs requests on several threads and the adapter shares one connection, so every statement runs inside one `Mutex`.

**Redis** (`RedisTodoRepository`, [redis](https://github.com/redis/redis-rb) gem). Keys follow API.md: `next_id` is an `INCR` counter, `todo:<id>` holds the todo as JSON in the API resource shape, and `ids` is a sorted set with id as member and score. `save` runs `SET` and `ZADD` in one `MULTI`; `delete` runs `DEL` and `ZREM` in one `MULTI` and returns whether `DEL` removed a key. `all` reads ids with `ZRANGE` and the todos with one `MGET`. The constructor sends `PING`, so a wrong `REDIS_URL` fails at startup. The `Redis` client serializes calls with its own `Monitor`, so the adapter adds no `Mutex`.

**Port unchanged.** Ruby reports I/O failures by raising, and `TodoRepository` methods can already raise, so the port did not change. A database error propagates to the controller's `error StandardError` handler and becomes a 500.

**Files changed to add storage:**
- added `lib/adapters/repositories/sqlite_todo_repository.rb`, `lib/adapters/repositories/redis_todo_repository.rb`, `test/adapters/*`
- changed `app.rb` (backend choice, bind to `127.0.0.1`), `Gemfile`, `Gemfile.lock`, `.gitignore`
- unchanged: everything in `lib/entities/` and `lib/use_cases/`, plus the controller and presenter

## Request walkthrough: `PATCH /todos/1 {"completed":true}`

1. Puma receives the request and passes it to the Rack app built in `app.rb`.
2. `TodosController`'s `patch "/todos/:id"` route (`lib/adapters/http/todos_controller.rb`) runs. `todo_id` checks that `"1"` matches `/\A[1-9]\d*\z/` and converts it to `1`. `json_body` parses the body and checks it is a JSON object. `field(body, "completed", TrueClass, FalseClass)` returns `true`; `title` and `description` are absent, so they become `nil`.
3. The controller builds `UseCases::UpdateTodo::Input.new(id: 1, title: nil, description: nil, completed: true)` and calls `@update.call(input)`.
4. `UpdateTodo#call` (`lib/use_cases/update_todo.rb`) calls `@repository.find(1)`. `InMemoryTodoRepository#find` locks the mutex and returns a copy of the stored todo, or `nil`, which raises `TodoNotFound` (404).
5. The use case calls `todo.update(now: Time.now.utc, completed: true, ...)`. `Entities::Todo#update` leaves `title` and `description` alone because they are `nil`, sets `completed` to `true`, and sets `updated_at`.
6. The use case calls `@repository.save(todo)`, which locks the mutex and stores a copy under id 1.
7. The use case returns `TodoOutput.from(todo)`.
8. The controller passes the output to `TodoPresenter.one`, which returns the JSON string. Sinatra sends it with status 200 and `content-type: application/json`.

## Running locally

Prerequisites: Ruby 4.0 and Bundler 4.

```bash
cd ruby/clean
bundle config set --local path vendor/bundle   # install gems into this folder, not globally
bundle install
bundle exec ruby app.rb                        # in-memory, listens on 127.0.0.1:8401
PORT=9000 bundle exec ruby app.rb              # override the port
STORAGE=sqlite bundle exec ruby app.rb         # SQLite file ./todos.db
STORAGE=sqlite SQLITE_PATH=/tmp/t.db bundle exec ruby app.rb
STORAGE=redis bundle exec ruby app.rb          # needs Redis: run `docker compose up -d` in the repo root first
```

Tests:

```bash
bundle exec rake test                          # Redis adapter tests are skipped if REDIS_URL is unreachable
```

curl examples:

```bash
curl -s localhost:8401/todos
curl -s -X POST localhost:8401/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s localhost:8401/todos/1
curl -s -X PATCH localhost:8401/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:8401/todos/1
```

Smoke test (needs an empty store; SQLite and Redis keep data between runs, so reset first):

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"      # before STORAGE=sqlite
../../reset_storage.sh redis todos:ruby:clean:     # before STORAGE=redis
../../smoke_test.sh http://localhost:8401
```
