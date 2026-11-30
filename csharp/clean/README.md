# Todo API in C#: Clean Architecture

An ASP.NET Core minimal API (.NET 10) that serves the Todo contract in [../../API.md](../../API.md) with in-memory, SQLite, or Redis storage, chosen by `STORAGE` at startup. The code follows the Clean Architecture layout from [../../ARCHITECTURE.md](../../ARCHITECTURE.md): one project per layer, and project references only point inward, so the compiler rejects any outward dependency. Default port is 8601.

## Directory tree

```
clean/
  Todos.sln                                    solution file listing all five projects
  .gitignore                                   ignores bin/, obj/, todos.db*
  src/
    Todos.Domain/                              entities layer (no project references)
      Todos.Domain.csproj                      class library, references nothing
      Todo.cs                                  entity: Todo with title/description rules in its setters
      TodoValidationException.cs               domain error for rule violations
    Todos.Application/                         use cases layer (references Domain)
      Todos.Application.csproj                 class library, references Todos.Domain
      ITodoRepository.cs                       port: repository interface owned by the use cases
      Dtos.cs                                  input DTOs (CreateTodoInput, UpdateTodoInput) and output DTO (TodoOutput)
      TodoNotFoundException.cs                 use-case error for a missing todo
      ListTodos.cs                             use case: list todos sorted by id
      GetTodo.cs                               use case: fetch one todo
      CreateTodo.cs                            use case: validate, take an id, save
      UpdateTodo.cs                            use case: apply a partial patch
      DeleteTodo.cs                            use case: remove a todo
    Todos.Infrastructure/                      interface adapters layer (references Application)
      Todos.Infrastructure.csproj              class library, references Todos.Application, Microsoft.Data.Sqlite, StackExchange.Redis
      InMemoryTodoRepository.cs                adapter: implements ITodoRepository with a dictionary and a lock
      SqliteTodoRepository.cs                  adapter: implements ITodoRepository with a SQLite file
      RedisTodoRepository.cs                   adapter: implements ITodoRepository with Redis; also parses REDIS_URL
      StoredTimestamp.cs                       adapter helper: DateTime <-> RFC 3339 text for both stores
    Todos.Api/                                 frameworks & drivers + HTTP adapters (references all)
      Todos.Api.csproj                         web project, references Domain, Application, Infrastructure
      Program.cs                               composition root: PORT, STORAGE, JSON options, DI registrations
      TodoEndpoints.cs                         HTTP adapter: routes, request -> input DTO, errors -> status codes
      RequestJson.cs                           HTTP adapter: id parsing and hand-written JSON type checks
      TodoPresenter.cs                         presenter: TodoOutput -> snake_case JSON response, error body
  tests/
    Todos.Tests/
      Todos.Tests.csproj                       xUnit project, references Domain, Application, Infrastructure
      TodoTests.cs                             entity rule tests
      UpdateTodoTests.cs                       UpdateTodo/CreateTodo use-case tests against the in-memory repository
      SqliteTodoRepositoryTests.cs             SQLite adapter tests on a temp file, plus use cases against it
      RedisTodoRepositoryTests.cs              Redis adapter tests; skipped when Redis is not reachable
```

## How the architecture is applied

**Dependency direction is enforced by project references.** `Todos.Domain.csproj` references nothing. `Todos.Application.csproj` references only Domain. `Todos.Infrastructure.csproj` references only Application (and Domain through it), plus the two database packages. `Todos.Api.csproj` references all three because it is the composition root. If `Todo.cs` tried to use `ITodoRepository` or anything from ASP.NET Core, the build would fail: the Domain project cannot see those types.

**Entities.** `src/Todos.Domain/Todo.cs` holds the title rule (trimmed, 1-200 characters) and the description rule (at most 2000 characters). The `Title` and `Description` setters run these checks, so a `Todo` instance never holds an invalid value. The class has no attributes, no JSON, and no storage code.

**Use cases.** Each operation is its own class in `src/Todos.Application/` with one `Execute` method. Each takes a plain input DTO or id and returns `TodoOutput` from `Dtos.cs`, or throws `TodoValidationException` / `TodoNotFoundException`. The use cases depend on `ITodoRepository`, which is declared in the same project (`ITodoRepository.cs`). The port lives with the code that needs it, not with the storage that implements it.

**Interface adapters.** `src/Todos.Infrastructure/InMemoryTodoRepository.cs` implements the port. It stores a private `Row` record per todo and returns a new `Todo` on every read, so a use case's change is only visible after `Save`, as with a database. `src/Todos.Api/TodoEndpoints.cs`, `RequestJson.cs`, and `TodoPresenter.cs` translate HTTP to input DTOs and `TodoOutput` to JSON. The request body is parsed with `JsonDocument` and each field is type-checked by hand, because minimal API auto-binding returns ProblemDetails or an empty body on bad input, and the contract requires `{"error": "..."}`.

**Frameworks & drivers / composition root.** `src/Todos.Api/Program.cs` is the only file that names every concrete type. It reads `PORT` and `STORAGE`, sets `JsonNamingPolicy.SnakeCaseLower`, and registers the chosen repository and five use cases as singletons. Nothing else constructs a repository (except tests).

**Errors.** One endpoint filter (`MapErrors` in `TodoEndpoints.cs`) wraps the `/todos` route group and maps `JsonException`, `InvalidRequestException`, and `TodoValidationException` to 400, and `TodoNotFoundException` to 404.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. ASP.NET Core routing matches `PATCH /todos/{id}` in `TodoEndpoints.cs`. The handler receives `id` as a string, the `HttpRequest`, and the `UpdateTodo` singleton from DI. The `MapErrors` filter wraps the call.
2. `RequestJson.ParseId("1")` returns `1L`. A value like `abc` throws `InvalidRequestException` and the filter returns 400.
3. `RequestJson.ReadObjectAsync` parses the body with `JsonDocument.ParseAsync`. `OptionalString(body, "title")` and `OptionalString(body, "description")` return null because those properties are absent (`TryGetProperty` is false). `OptionalBool(body, "completed")` returns `true`. `{"completed": "yes"}` would throw `InvalidRequestException`.
4. The handler builds `UpdateTodoInput(1, null, null, true)` and calls `UpdateTodo.Execute` (`src/Todos.Application/UpdateTodo.cs`).
5. `UpdateTodo` calls `repository.FindById(1)`. `InMemoryTodoRepository` takes its lock, finds the `Row`, and returns a new `Todo`. A missing id makes the use case throw `TodoNotFoundException`, which becomes 404.
6. Only `Completed` is non-null, so the use case sets `todo.Completed = true`, sets `UpdatedAt`, and calls `repository.Save(todo)`, which replaces the stored `Row` under the lock.
7. The use case returns `TodoOutput.From(todo)`. `TodoPresenter.Present` turns it into `TodoResponse` with RFC 3339 timestamps, and `Results.Ok` serializes it with snake_case names: `{"id":1,"title":"Buy milk","description":"2% please","completed":true,"created_at":"...","updated_at":"..."}`.

## Storage backends

`src/Todos.Api/Program.cs` reads `STORAGE` (`memory` by default, `sqlite`, `redis`) and builds one `ITodoRepository` before the host starts. An unknown value, a bad `REDIS_URL`, or an unreachable Redis prints `storage setup failed: ...` and exits with status 1. The repository is registered as a singleton; the use cases receive it through their constructors and never learn which one it is.

| `STORAGE` | Class | Library | Settings |
|-----------|-------|---------|----------|
| `memory`  | `InMemoryTodoRepository` | none | data is lost on restart |
| `sqlite`  | `SqliteTodoRepository` | `Microsoft.Data.Sqlite` 10.0.0 | `SQLITE_PATH`, default `todos.db` in the working directory |
| `redis`   | `RedisTodoRepository` | `StackExchange.Redis` 2.13.23 | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:csharp:clean:` |

**SQLite.** The constructor creates the `todos` table from API.md. `Save` is an upsert (`INSERT ... ON CONFLICT (id) DO UPDATE`), with `completed` stored as 0/1 and timestamps as RFC 3339 UTC text with 7 fractional digits, so a `DateTime` reads back unchanged. Reads build a new `Todo` from the row through its constructor and setters, so the entity rules run on loaded data too. `CreateTodo` calls `NextId()` before the row exists, so `AUTOINCREMENT` can't supply the id. A one-row `todo_sequence` table holds the counter instead; `NextId` bumps it with a single `UPDATE ... RETURNING`. On first creation it starts at the highest id already in `todos`/`sqlite_sequence`, and it never goes down, so ids are not reused after a delete or a restart. Each call opens its own connection from Microsoft.Data.Sqlite's pool, because one `SqliteConnection` must not be shared across threads.

**Redis.** Keys follow API.md: `INCR <prefix>next_id` allocates an id, `<prefix>todo:<id>` holds the todo as JSON (snake_case, same fields as the API resource), and `<prefix>ids` is a sorted set with member and score equal to the id. `Save` writes the JSON and the `ids` entry in one `MULTI`/`EXEC`; `Delete` removes both the same way and returns whether the key existed. `FindAll` reads `ids` with `ZRANGE` and fetches the todos with one `MGET`. One `ConnectionMultiplexer` is shared by all requests; StackExchange.Redis designs it to be shared and thread-safe. `REDIS_URL` (`redis://[user:password@]host:port[/db]`) is parsed into `ConfigurationOptions` in `RedisTodoRepository.ParseUrl`.

**What changed to add storage.** Only the outer layers:

- added `src/Todos.Infrastructure/SqliteTodoRepository.cs`, `RedisTodoRepository.cs`, `StoredTimestamp.cs`
- `src/Todos.Infrastructure/Todos.Infrastructure.csproj`: two package references
- `src/Todos.Api/Program.cs`: `STORAGE` switch, and binding to `127.0.0.1`
- added `tests/Todos.Tests/SqliteTodoRepositoryTests.cs`, `RedisTodoRepositoryTests.cs`

`Todos.Domain` and `Todos.Application` are unchanged, including `ITodoRepository`. Its synchronous methods can already report a database failure: the adapters let `SqliteException` or `RedisException` propagate, and ASP.NET Core returns 500. The database packages are referenced only by `Todos.Infrastructure.csproj`. Domain and Application don't reference that project, so `using Microsoft.Data.Sqlite;` in either would not compile.

## Run locally

Prerequisite: .NET 10 SDK. On macOS: `brew install --cask dotnet-sdk`, or use the installer from https://dotnet.microsoft.com/download. Check with `dotnet --version`.

```bash
cd csharp/clean

# start on the default port 8601
dotnet run --project src/Todos.Api

# or pick a port
PORT=9000 dotnet run --project src/Todos.Api

# SQLite, stored in ./todos.db
STORAGE=sqlite dotnet run --project src/Todos.Api
STORAGE=sqlite SQLITE_PATH=/tmp/todos.db dotnet run --project src/Todos.Api

# Redis: start it once from the repo root, then run
(cd ../.. && docker compose up -d)
STORAGE=redis dotnet run --project src/Todos.Api

# unit tests (Redis tests are skipped if nothing answers at REDIS_URL)
dotnet test
```

Try it:

```bash
curl -s localhost:8601/todos
curl -s -X POST localhost:8601/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8601/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:8601/todos/1
```

Smoke test against a freshly started server. SQLite and Redis keep data between runs, so reset them before starting the server:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"     # STORAGE=sqlite
../../reset_storage.sh redis todos:csharp:clean:  # STORAGE=redis
../../smoke_test.sh http://localhost:8601
```
