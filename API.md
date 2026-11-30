# Todo API contract

Every implementation in this repo serves the same HTTP API. Storage is in-memory; data resets on restart.

## Resource

```json
{
  "id": 1,
  "title": "Buy milk",
  "description": "2% please",
  "completed": false,
  "created_at": "2026-11-26T10:00:00Z",
  "updated_at": "2026-11-26T10:00:00Z"
}
```

- `id`: positive integer, assigned by the server, starting at 1, never reused.
- `title`: required, trimmed, 1-200 characters.
- `description`: optional, defaults to `""`, max 2000 characters.
- `completed`: defaults to `false`.
- `created_at` / `updated_at`: RFC 3339 timestamps in UTC.

## Endpoints

| Method | Path          | Body                                          | Success                 |
|--------|---------------|-----------------------------------------------|-------------------------|
| GET    | `/todos`      | none                                           | `200` array, sorted by `id` |
| GET    | `/todos/:id`  | none                                           | `200` todo              |
| POST   | `/todos`      | `{"title": "...", "description": "..."}`      | `201` todo              |
| PATCH  | `/todos/:id`  | any subset of `title`, `description`, `completed` | `200` todo          |
| DELETE | `/todos/:id`  | none                                           | `204`, empty body       |

`PATCH /todos/:id` covers both editing and marking done:

```bash
curl -X PATCH localhost:8101/todos/1 -H 'content-type: application/json' -d '{"title":"Buy oat milk"}'
curl -X PATCH localhost:8101/todos/1 -H 'content-type: application/json' -d '{"completed":true}'
```

## Errors

Errors return JSON: `{"error": "<message>"}`.

| Status | When |
|--------|------|
| `400`  | Malformed JSON, body not a JSON object, wrong field types (including `null`), empty/too-long title, too-long description, `:id` that is not a positive integer (`abc`, `0`, `-1`) |
| `404`  | No todo with that id |

## Default ports

Each service reads `PORT` from the environment, falling back to:

| Language   | clean | ddd  |
|------------|-------|------|
| Go         | 8101  | 8102 |
| Rust       | 8201  | 8202 |
| Elixir     | 8301  | 8302 |
| Ruby       | 8401  | 8402 |
| C++        | 8501  | 8502 |
| C#         | 8601  | 8602 |
| Python     | 8701  | 8702 |
| TypeScript | 8801  | 8802 |
| Java       | 8901  | 8902 |
| Kotlin     | 9001  | 9002 |
| PHP        | 9101  | 9102 |
| Swift      | 9201  | 9202 |

Servers listen on `127.0.0.1` only.

## Storage

Every service supports three storage backends, chosen at startup. Only the outermost layer knows which one is in use.

| Env var        | Default                        | Meaning |
|----------------|--------------------------------|---------|
| `STORAGE`      | `memory`                       | `memory`, `sqlite`, or `redis` |
| `SQLITE_PATH`  | `todos.db` (in the working dir) | SQLite database file |
| `REDIS_URL`    | `redis://localhost:6380`       | Redis server (`docker compose up -d` at the repo root) |
| `REDIS_PREFIX` | `todos:<lang>:<arch>:`, e.g. `todos:go:clean:` | Key prefix, so all services can share one Redis |

An unknown `STORAGE` value fails at startup with a clear message.

### SQLite schema

```sql
CREATE TABLE IF NOT EXISTS todos (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,  -- AUTOINCREMENT: ids never reused
  title       TEXT    NOT NULL,
  description TEXT    NOT NULL DEFAULT '',
  completed   INTEGER NOT NULL DEFAULT 0,         -- 0/1
  created_at  TEXT    NOT NULL,                   -- RFC 3339 UTC
  updated_at  TEXT    NOT NULL
);
```

The adapter creates the table on startup. Repositories with a separate `nextId` step may add a sequence table instead, as long as ids are never reused, even across restarts.

### Redis layout

| Key                     | Type       | Holds |
|-------------------------|------------|-------|
| `<prefix>next_id`       | string     | counter, `INCR` to allocate an id |
| `<prefix>todo:<id>`     | string     | the todo as JSON, same shape as the API resource |
| `<prefix>ids`           | sorted set | member and score = id; `ZRANGE` gives id order |

Delete removes both `todo:<id>` and the `ids` member.

## Smoke test

`./smoke_test.sh http://localhost:8101` runs every endpoint against a server with an empty store and checks status codes and fields. Persistent stores keep data between runs, so reset first:

```bash
./reset_storage.sh sqlite go/clean/todos.db
./reset_storage.sh redis todos:go:clean:
```
