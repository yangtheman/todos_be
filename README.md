# todos_be

The same Todo REST API written in 12 languages, each in two architectures: Clean Architecture and Domain-Driven Design. Every implementation targets one contract and one smoke test, so you can compare structure without behavior differences getting in the way.

- [API.md](API.md): endpoints, payloads, status codes, default ports
- [ARCHITECTURE.md](ARCHITECTURE.md): what each architecture means here and how the two differ
- [smoke_test.sh](smoke_test.sh): contract test, run against any server
- [reset_storage.sh](reset_storage.sh): empties one service's SQLite file or Redis keys
- [docker-compose.yml](docker-compose.yml): Redis for `STORAGE=redis`
- [.vscode/](.vscode): JDK 21 pinning, Java launch configs, Kotlin/Maven tasks

## Implementations

| Language   | Clean | DDD | Stack (HTTP; SQLite, Redis) | Smoke-tested |
|------------|-------|-----|------------------------------|--------------|
| Go | [go/clean](go/clean) | [go/ddd](go/ddd) | stdlib `net/http`; modernc.org/sqlite, go-redis | yes |
| Rust | [rust/clean](rust/clean) | [rust/ddd](rust/ddd) | axum, tokio, serde; rusqlite, redis | yes |
| Elixir | [elixir/clean](elixir/clean) | [elixir/ddd](elixir/ddd) | Plug, Bandit, Jason; exqlite, Redix | yes |
| Ruby | [ruby/clean](ruby/clean) | [ruby/ddd](ruby/ddd) | Sinatra, Puma; sqlite3, redis-rb | yes |
| C++ | [cpp/clean](cpp/clean) | [cpp/ddd](cpp/ddd) | no third-party deps: POSIX sockets, system libsqlite3, hand-written Redis client | yes |
| C# | [csharp/clean](csharp/clean) | [csharp/ddd](csharp/ddd) | ASP.NET Core minimal APIs; Microsoft.Data.Sqlite, StackExchange.Redis | **no** (.NET SDK not installed) |
| Python | [python/clean](python/clean) | [python/ddd](python/ddd) | stdlib `http.server`, `sqlite3`; redis-py | yes |
| TypeScript | [typescript/clean](typescript/clean) | [typescript/ddd](typescript/ddd) | `node:http`, `node:sqlite`, native TS type stripping; node-redis | yes |
| Java | [java/clean](java/clean) | [java/ddd](java/ddd) | Spring Boot, Maven; sqlite-jdbc, Jedis | yes |
| Kotlin | [kotlin/clean](kotlin/clean) | [kotlin/ddd](kotlin/ddd) | Ktor, Gradle; sqlite-jdbc, Jedis | yes |
| PHP | [php/clean](php/clean) | [php/ddd](php/ddd) | no deps: `php -S`, PDO SQLite, hand-written Redis client | **no** (PHP not installed) |
| Swift | [swift/clean](swift/clean) | [swift/ddd](swift/ddd) | Vapor, SwiftPM; system SQLite3, RediStack | yes |

"Smoke-tested" means every endpoint check in `smoke_test.sh` passed against both architectures on all three stores (memory, SQLite, Redis), plus each project's unit tests. The C# and PHP code was written and reviewed by hand but has never been compiled or run; expect fixes on first build.

Each folder's README covers how the architecture maps to its files, walks one request through the layers, and shows how to run it locally.

## Endpoints

```
GET    /todos        list all
GET    /todos/:id    get one
POST   /todos        create            {"title": "...", "description": "..."}
PATCH  /todos/:id    edit or mark done {"title": "..."} / {"completed": true}
DELETE /todos/:id    delete
```

## Quick start

```bash
cd go/clean
go run ./cmd/server          # listens on :8101
../../smoke_test.sh http://localhost:8101
```

## Storage

Every version runs on three stores, picked with `STORAGE` at startup: `memory` (default), `sqlite`, or `redis`. The domain and use-case code is identical across all three; only the repository adapter and the wiring in `main` differ. Adding real databases did force two storage-agnostic changes inward in some languages (fallible repository interfaces, and a `reconstitute` constructor on DDD aggregates); [ARCHITECTURE.md](ARCHITECTURE.md#what-a-real-database-forced-inward) explains both. See [ARCHITECTURE.md](ARCHITECTURE.md#swapping-storage) and the "Storage backends" section of each folder's README.

```bash
docker compose up -d                                   # Redis on localhost:6380
cd go/clean
STORAGE=sqlite go run ./cmd/server                     # writes todos.db
STORAGE=redis  go run ./cmd/server                     # keys under todos:go:clean:

../../reset_storage.sh sqlite todos.db                 # empty the store before smoke testing
../../reset_storage.sh redis todos:go:clean:
```

Env vars, schema and key layout: [API.md](API.md#storage).
