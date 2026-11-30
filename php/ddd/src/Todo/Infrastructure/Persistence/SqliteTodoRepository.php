<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure\Persistence;

use Todos\Todo\Domain\Description;
use Todos\Todo\Domain\Title;
use Todos\Todo\Domain\Todo;
use Todos\Todo\Domain\TodoId;
use Todos\Todo\Domain\TodoRepository;

/**
 * Repository backed by SQLite through PDO. The `todos` table follows API.md: RFC 3339 text
 * timestamps and `completed` as 0/1. Rows become aggregates through Todo::reconstitute(),
 * so loading records no domain events.
 *
 * The domain asks for an id before the row exists (`nextId()` then `save()`), so ids come
 * from a separate AUTOINCREMENT table, `todo_ids`. AUTOINCREMENT never hands out a value
 * twice, even after the row is deleted or the server restarts.
 */
final readonly class SqliteTodoRepository implements TodoRepository
{
    private const string SCHEMA = <<<'SQL'
        CREATE TABLE IF NOT EXISTS todos (
          id          INTEGER PRIMARY KEY AUTOINCREMENT,
          title       TEXT    NOT NULL,
          description TEXT    NOT NULL DEFAULT '',
          completed   INTEGER NOT NULL DEFAULT 0,
          created_at  TEXT    NOT NULL,
          updated_at  TEXT    NOT NULL
        );
        CREATE TABLE IF NOT EXISTS todo_ids (
          id INTEGER PRIMARY KEY AUTOINCREMENT
        );
        SQL;

    private const string COLUMNS = 'id, title, description, completed, created_at, updated_at';

    private \PDO $db;

    public function __construct(string $path)
    {
        $this->db = new \PDO('sqlite:' . $path, null, null, [
            \PDO::ATTR_ERRMODE => \PDO::ERRMODE_EXCEPTION,
            \PDO::ATTR_DEFAULT_FETCH_MODE => \PDO::FETCH_ASSOC,
            \PDO::ATTR_TIMEOUT => 5, // seconds to wait on a locked database
        ]);
        $this->db->exec(self::SCHEMA);
    }

    public function nextId(): TodoId
    {
        $this->db->exec('INSERT INTO todo_ids DEFAULT VALUES');
        $id = (int) $this->db->lastInsertId();
        // The row has done its job; sqlite_sequence keeps the high-water mark.
        $this->db->prepare('DELETE FROM todo_ids WHERE id = ?')->execute([$id]);
        return new TodoId($id);
    }

    public function findById(TodoId $id): ?Todo
    {
        $stmt = $this->db->prepare('SELECT ' . self::COLUMNS . ' FROM todos WHERE id = ?');
        $stmt->execute([$id->value]);
        $row = $stmt->fetch();
        return $row === false ? null : self::toAggregate($row);
    }

    public function findAll(): array
    {
        $rows = $this->db->query('SELECT ' . self::COLUMNS . ' FROM todos ORDER BY id')->fetchAll();
        return array_map(self::toAggregate(...), $rows);
    }

    public function save(Todo $todo): void
    {
        $this->db->prepare(<<<'SQL'
            INSERT INTO todos (id, title, description, completed, created_at, updated_at)
            VALUES (:id, :title, :description, :completed, :created_at, :updated_at)
            ON CONFLICT (id) DO UPDATE SET
              title = excluded.title,
              description = excluded.description,
              completed = excluded.completed,
              updated_at = excluded.updated_at
            SQL)->execute([
            'id' => $todo->id->value,
            'title' => $todo->title->value,
            'description' => $todo->description->value,
            'completed' => $todo->completed ? 1 : 0,
            'created_at' => self::toRfc3339($todo->createdAt),
            'updated_at' => self::toRfc3339($todo->updatedAt),
        ]);
    }

    public function delete(TodoId $id): void
    {
        $this->db->prepare('DELETE FROM todos WHERE id = ?')->execute([$id->value]);
    }

    /** @param array<string, mixed> $row */
    private static function toAggregate(array $row): Todo
    {
        return Todo::reconstitute(
            new TodoId((int) $row['id']),
            new Title((string) $row['title']),
            new Description((string) $row['description']),
            (int) $row['completed'] === 1,
            self::toUnix((string) $row['created_at']),
            self::toUnix((string) $row['updated_at']),
        );
    }

    private static function toRfc3339(int $unix): string
    {
        return gmdate('Y-m-d\TH:i:s\Z', $unix);
    }

    private static function toUnix(string $rfc3339): int
    {
        return (new \DateTimeImmutable($rfc3339))->getTimestamp();
    }
}
