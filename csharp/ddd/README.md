# Todo API in C#: Domain-Driven Design

An ASP.NET Core minimal API (.NET 10) that serves the Todo contract in [../../API.md](../../API.md) with in-memory, SQLite, or Redis storage, chosen by `STORAGE` at startup. The code models one bounded context, `todo`, with the tactical DDD patterns from [../../ARCHITECTURE.md](../../ARCHITECTURE.md): a `Todo` aggregate root, value objects (`TodoId`, `Title`, `Description`), domain events, a repository interface in the domain, and an application service that coordinates them. Default port is 8602.

## Directory tree

```
ddd/
  Todos.sln                                         solution file listing all five projects
  .gitignore                                        ignores bin/, obj/, todos.db*
  src/
    Todos.Domain/                                   domain layer of the todo context (no project references)
      Todos.Domain.csproj                           class library, references nothing
      Todo.cs                                       aggregate root: Create, Rename, ChangeDescription, Complete, Reopen, Delete
      TodoId.cs                                     value object: positive id
      Title.cs                                      value object: trimmed, 1-200 characters
      Description.cs                                value object: at most 2000 characters, Empty default
      Events/TodoEvents.cs                          domain events: TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted
      ITodoRepository.cs                            repository interface for whole aggregates
      TodoValidationException.cs                    domain error: invalid value
      TodoNotFoundException.cs                      domain error: unknown id
    Todos.Application/                              application layer (references Domain)
      Todos.Application.csproj                      class library, references Todos.Domain
      TodoApplicationService.cs                     application service: load, call domain verbs, save, publish
      Commands.cs                                   CreateTodoCommand, UpdateTodoCommand
      TodoDto.cs                                    read model returned to callers
      IDomainEventPublisher.cs                      port for publishing events
    Todos.Infrastructure/                           infrastructure layer (references Domain, Application, ASP.NET Core)
      Todos.Infrastructure.csproj                   class library: Microsoft.AspNetCore.App, Microsoft.Data.Sqlite, StackExchange.Redis
      Persistence/InMemoryTodoRepository.cs         repository implementation: dictionary + lock, rehydrates aggregates
      Persistence/SqliteTodoRepository.cs           repository implementation: SQLite file
      Persistence/RedisTodoRepository.cs            repository implementation: Redis; also parses REDIS_URL
      Persistence/StoredTimestamp.cs                persistence helper: DateTime <-> RFC 3339 text for both stores
      Events/LoggingDomainEventPublisher.cs         event publisher: writes each event to the log
      Http/TodoEndpoints.cs                         HTTP interface: routes, error -> status mapping
      Http/RequestJson.cs                           HTTP interface: id parsing and hand-written JSON type checks
      Http/TodoResponse.cs                          HTTP interface: snake_case response and error shapes
    Todos.Api/                                      host (references all)
      Todos.Api.csproj                              web project
      Program.cs                                    composition root: PORT, STORAGE, JSON options, DI registrations
  tests/
    Todos.Tests/
      Todos.Tests.csproj                            xUnit project, references Domain, Application, Infrastructure
      ValueObjectTests.cs                           Title, Description, TodoId validation and equality
      TodoTests.cs                                  aggregate behavior and recorded events
      TodoApplicationServiceTests.cs                application service with in-memory repository and a recording publisher
      SqliteTodoRepositoryTests.cs                  SQLite repository tests on a temp file, plus the application service against it
      RedisTodoRepositoryTests.cs                   Redis repository tests; skipped when Redis is not reachable
```

The solution has one bounded context, so each layer of that context is one project. Separate projects keep the domain free of ASP.NET Core and database drivers: only `Todos.Infrastructure` and `Todos.Api` reference the web framework, and only `Todos.Infrastructure` references the database packages. With a second context, each context would get its own set of projects (or a top-level folder per context).

## How the architecture is applied

**Aggregate root.** `src/Todos.Domain/Todo.cs` has a private constructor and private setters. State changes only through `Create`, `Rename`, `ChangeDescription`, `Complete`, `Reopen`, and `Delete`. Each method records a domain event in a private list when state changes; calling `Complete` on a completed todo is a no-op and records nothing. `Rehydrate` rebuilds an aggregate from storage without recording events. `PullEvents` returns and clears the recorded events.

**Value objects.** `TodoId.cs`, `Title.cs`, and `Description.cs` are immutable records that validate in their constructors. `new Title("   ")` throws `TodoValidationException`, so a `Todo` can never hold an invalid title. Records give value equality, which `Rename` uses to skip no-op renames.

**Domain events.** `src/Todos.Domain/Events/TodoEvents.cs` defines the five events from ARCHITECTURE.md. ARCHITECTURE.md lists no event for a description change, so `ChangeDescription` records none.

**Repository.** `src/Todos.Domain/ITodoRepository.cs` works in whole aggregates (`NextId`, `FindById`, `FindAll`, `Save`, `Delete`) and lives in the domain. `src/Todos.Infrastructure/Persistence/InMemoryTodoRepository.cs` implements it with a `Dictionary` guarded by a `Lock`, stores a private `Row` record, and rehydrates a new aggregate on each read.

**Application service.** `src/Todos.Application/TodoApplicationService.cs` holds no business rules. It builds value objects from command fields, loads the aggregate, calls domain verbs, saves, and then publishes `todo.PullEvents()` through `IDomainEventPublisher`. Events go out only after `Save` returns. It returns `TodoDto` so the HTTP layer never holds a live aggregate.

**Ubiquitous language.** The patch `{"completed": true}` becomes `todo.Complete(now)`, `{"completed": false}` becomes `todo.Reopen(now)`, and `{"title": ...}` becomes `todo.Rename(title, now)`. There is no `SetCompleted`.

**Infrastructure.** `LoggingDomainEventPublisher.cs` logs each event (record `ToString`, for example `TodoCompleted { TodoId = 1, OccurredAt = ... }`). `Http/` reads the body with `JsonDocument`, type-checks each field with `TryGetProperty` and `ValueKind`, and maps `JsonException`, `InvalidRequestException`, and `TodoValidationException` to 400 and `TodoNotFoundException` to 404 in one endpoint filter. `src/Todos.Api/Program.cs` picks the repository from `STORAGE` and wires everything as singletons.

## Request walkthrough: `PATCH /todos/1 {"completed": true}`

1. Routing matches `PATCH /todos/{id}` in `src/Todos.Infrastructure/Http/TodoEndpoints.cs`. The handler gets `id` as a string, the `HttpRequest`, and the `TodoApplicationService` singleton. The `MapErrors` filter wraps the call.
2. `RequestJson.ParseId("1")` returns `1L`; `abc` would give 400.
3. `RequestJson.ReadObjectAsync` parses the body. `title` and `description` are absent, so they become null; `completed` is `true`. A non-boolean `completed` gives 400.
4. The handler calls `service.Update(new UpdateTodoCommand(1, null, null, true))`.
5. `TodoApplicationService.Update` builds `new TodoId(1)` and calls `repository.FindById`. `InMemoryTodoRepository` takes its lock and calls `Todo.Rehydrate` with fresh `TodoId`, `Title`, and `Description` value objects. If the id is unknown, the service throws `TodoNotFoundException` and the filter returns 404.
6. No title or description is present, so no value objects are built. `Completed == true`, so the service calls `todo.Complete(now)`. The aggregate sets `Completed`, sets `UpdatedAt`, and records `TodoCompleted`.
7. `SaveAndPublish` calls `repository.Save(todo)`, which replaces the stored `Row` under the lock, then `publisher.Publish(todo.PullEvents())`. `LoggingDomainEventPublisher` logs `Domain event: TodoCompleted { TodoId = 1, OccurredAt = ... }`.
8. The service returns `TodoDto.From(todo)`. The handler converts it to `TodoResponse` and `Results.Ok` serializes it with snake_case names and status 200.

## Storage backends

`src/Todos.Api/Program.cs` reads `STORAGE` (`memory` by default, `sqlite`, `redis`) and builds one `ITodoRepository` before the host starts. An unknown value, a bad `REDIS_URL`, or an unreachable Redis prints `storage setup failed: ...` and exits with status 1. The repository is registered as a singleton; `TodoApplicationService` receives it through its constructor and never learns which one it is.

| `STORAGE` | Class | Library | Settings |
|-----------|-------|---------|----------|
| `memory`  | `InMemoryTodoRepository` | none | data is lost on restart |
| `sqlite`  | `SqliteTodoRepository` | `Microsoft.Data.Sqlite` 10.0.0 | `SQLITE_PATH`, default `todos.db` in the working directory |
| `redis`   | `RedisTodoRepository` | `StackExchange.Redis` 2.13.23 | `REDIS_URL`, default `redis://localhost:6380`; `REDIS_PREFIX`, default `todos:csharp:ddd:` |

All three map between the aggregate and stored data the same way: writes read `todo.Id.Value`, `todo.Title.Value`, and `todo.Description.Value`; reads call `Todo.Rehydrate` with new `TodoId`, `Title`, and `Description` value objects. Rehydrating records no events, and the value-object constructors re-check the stored values.

**SQLite.** The constructor creates the `todos` table from API.md. `Save` is an upsert (`INSERT ... ON CONFLICT (id) DO UPDATE`), with `completed` stored as 0/1 and timestamps as RFC 3339 UTC text with 7 fractional digits, so a `DateTime` reads back unchanged. The application service calls `NextId()` before the row exists, so `AUTOINCREMENT` can't supply the id. A one-row `todo_sequence` table holds the counter instead; `NextId` bumps it with a single `UPDATE ... RETURNING`. On first creation it starts at the highest id already in `todos`/`sqlite_sequence`, and it never goes down, so ids are not reused after a delete or a restart. Each call opens its own connection from Microsoft.Data.Sqlite's pool, because one `SqliteConnection` must not be shared across threads.

**Redis.** Keys follow API.md: `INCR <prefix>next_id` allocates an id, `<prefix>todo:<id>` holds the aggregate's state as JSON (snake_case, same fields as the API resource), and `<prefix>ids` is a sorted set with member and score equal to the id. `Save` writes the JSON and the `ids` entry in one `MULTI`/`EXEC`; `Delete` removes both the same way. `FindAll` reads `ids` with `ZRANGE` and fetches the todos with one `MGET`. One `ConnectionMultiplexer` is shared by all requests; StackExchange.Redis designs it to be shared and thread-safe. `REDIS_URL` (`redis://[user:password@]host:port[/db]`) is parsed into `ConfigurationOptions` in `RedisTodoRepository.ParseUrl`.

**What changed to add storage.** Only infrastructure and the host:

- added `src/Todos.Infrastructure/Persistence/SqliteTodoRepository.cs`, `RedisTodoRepository.cs`, `StoredTimestamp.cs`
- `src/Todos.Infrastructure/Todos.Infrastructure.csproj`: two package references
- `src/Todos.Api/Program.cs`: `STORAGE` switch, and binding to `127.0.0.1`
- added `tests/Todos.Tests/SqliteTodoRepositoryTests.cs`, `RedisTodoRepositoryTests.cs`

`Todos.Domain` and `Todos.Application` are unchanged, including `ITodoRepository`. Its synchronous methods can already report a database failure: the repositories let `SqliteException` or `RedisException` propagate, and ASP.NET Core returns 500. The database packages are referenced only by `Todos.Infrastructure.csproj`. Domain and Application don't reference that project, so `using StackExchange.Redis;` in either would not compile.

## Run locally

Prerequisite: .NET 10 SDK. On macOS: `brew install --cask dotnet-sdk`, or use the installer from https://dotnet.microsoft.com/download. Check with `dotnet --version`.

```bash
cd csharp/ddd

# start on the default port 8602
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
curl -s localhost:8602/todos
curl -s -X POST localhost:8602/todos -H 'content-type: application/json' -d '{"title":"Buy milk","description":"2% please"}'
curl -s -X PATCH localhost:8602/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
curl -s -i -X DELETE localhost:8602/todos/1
```

Domain events appear in the server log.

Smoke test against a freshly started server. SQLite and Redis keep data between runs, so reset them before starting the server:

```bash
../../reset_storage.sh sqlite "$PWD/todos.db"   # STORAGE=sqlite
../../reset_storage.sh redis todos:csharp:ddd:  # STORAGE=redis
../../smoke_test.sh http://localhost:8602
```
