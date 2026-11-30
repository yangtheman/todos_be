# Clean Architecture vs Domain-Driven Design

Each language folder has two versions of the same Todo API (see [API.md](API.md)). Both versions pass the same smoke test, so the only difference is how the code is organized.

## Clean Architecture (`<lang>/clean`)

The code is organized as concentric layers, and **source dependencies only point inward**:

```
frameworks & drivers   HTTP server, main/bootstrap, in-memory store
        │
interface adapters     HTTP handlers/controllers, presenters (entity -> JSON), repository implementation
        │
use cases              one class/function per operation: ListTodos, GetTodo, CreateTodo, UpdateTodo, DeleteTodo
        │              defines the ports (TodoRepository interface) it needs
entities               Todo struct + enterprise rules (title validation)
```

- Entities know nothing about HTTP, JSON, or storage.
- Each use case takes a plain input DTO and returns an output DTO or a domain error. It depends on the `TodoRepository` **port**, an interface it owns.
- Adapters implement the ports (in-memory repository) and translate between HTTP and use-case DTOs.
- `main` (the composition root) is the only place that knows every concrete type; it wires them together.
- The organizing question: *"which layer does this belong to, and does it depend only inward?"*

## Domain-Driven Design (`<lang>/ddd`)

The code is organized around the **domain model** of one bounded context, `todo`, using tactical DDD patterns:

```
todo/ (bounded context)
  domain/          Todo aggregate root, value objects (TodoId, Title, Description),
                   domain events (TodoCreated, TodoRenamed, TodoCompleted, TodoReopened, TodoDeleted),
                   domain errors, TodoRepository interface
  application/     TodoApplicationService: loads aggregates, calls domain behavior, saves, publishes events
  infrastructure/  in-memory repository, event publisher (logs events), HTTP interface
```

- **Aggregate root** `Todo` owns its invariants and exposes intention-revealing behavior: `create`, `rename`, `changeDescription`, `complete`, `reopen`. No public setters; state changes only through these methods.
- **Value objects** are immutable and validate themselves on construction (`Title` rejects blank or >200 chars), so an invalid `Title` cannot exist.
- **Domain events** are recorded by the aggregate when behavior happens and published by the application service after a successful save.
- **Repository** works in whole aggregates (`nextId`, `findById`, `findAll`, `save`, `delete`); its interface lives in the domain.
- **Ubiquitous language**: method names match how a user describes the action ("complete a todo", not "set completed=true"). `PATCH {"completed": true}` becomes `todo.complete()`.
- The organizing question: *"what does the business concept do, and where do its rules live?"*

## Swapping storage

Each service ships three repository implementations (in-memory, SQLite, Redis) that all satisfy the same repository interface. `STORAGE` picks one in the composition root (`main`), and nothing else changes:

| | Clean | DDD |
|---|---|---|
| Interface lives in | use cases (port) | domain |
| Implementations live in | interface adapters (persistence) | infrastructure (persistence) |
| Chosen in | composition root | composition root |
| Files changed to add SQLite/Redis | adapters + `main` only | infrastructure + `main` only |

The entity, use cases, aggregate, value objects and application service don't import a database library and don't know which store is active. SQLite rows and Redis JSON are mapped to and from the domain type inside the adapter.

### What a real database forced inward

Adding SQLite and Redis exposed two assumptions the in-memory version had hidden. Both are fixed by storage-agnostic changes to the inner layers, not by leaking database code into them.

1. **The repository interface must be able to fail (and sometimes wait).** An in-memory map never fails; a socket does.
   - Languages with exceptions (Ruby, Python, Java, Kotlin, C++, PHP, Elixir) needed no interface change: a database error raises through the existing signature and the HTTP layer turns it into a 500.
   - Languages with errors as values changed the signature: Rust returns `Result<_, RepositoryError>`, Swift marks methods `throws`. Go already returned `error`.
   - TypeScript made the interface return `Promise`s, because node-redis has no synchronous API.
2. **DDD needs a second constructor on the aggregate.** `Todo.create` records `TodoCreated`. Loading a stored todo is not a creation, and the aggregate's fields are private, so a repository has no honest way to rebuild one. Each DDD domain therefore exposes `reconstitute` (Go: `RestoreTodo`, C#: `Rehydrate`), which sets stored state and records no events. Python's public `__init__` already does this; `create` is its event-recording factory.

Clean versions needed only the first change, and only where the language demanded it. Their entity is a plain data structure the adapter can build directly, which is one practical difference between a data-centric entity and a behavior-rich aggregate that guards its own state.

## Where they overlap

Both use dependency inversion (the repository interface sits next to the code that needs it, not next to the database). The two are compatible; real systems often use DDD's model inside Clean Architecture's layers. They're kept apart here so each style is easy to see on its own.

## Main differences

| | Clean | DDD |
|---|---|---|
| Top-level split | by technical layer | by bounded context, then layer |
| Business rules live in | entity + use cases | aggregate + value objects |
| Operations modeled as | one use-case object per operation | methods on the aggregate, coordinated by an application service |
| Update semantics | `UpdateTodo` applies a partial patch | patch is translated into domain verbs (`rename`, `complete`, `reopen`) |
| Side effects | none beyond persistence | domain events published after save |
