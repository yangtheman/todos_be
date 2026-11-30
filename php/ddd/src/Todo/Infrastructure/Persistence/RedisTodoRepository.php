<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure\Persistence;

use Todos\Todo\Domain\Description;
use Todos\Todo\Domain\Title;
use Todos\Todo\Domain\Todo;
use Todos\Todo\Domain\TodoId;
use Todos\Todo\Domain\TodoRepository;

/**
 * Repository backed by Redis, key layout from API.md:
 *
 *   <prefix>next_id     string      INCR allocates an id; never decremented, so ids are not reused
 *   <prefix>todo:<id>   string      the aggregate as JSON, same shape as the API resource
 *   <prefix>ids         sorted set  member and score = id, so ZRANGE returns id order
 *
 * JSON becomes an aggregate through Todo::reconstitute(), so loading records no domain events.
 */
final readonly class RedisTodoRepository implements TodoRepository
{
    public function __construct(
        private RespClient $redis,
        private string $prefix,
    ) {
    }

    public function nextId(): TodoId
    {
        return new TodoId($this->redis->command('INCR', $this->prefix . 'next_id'));
    }

    public function findById(TodoId $id): ?Todo
    {
        $json = $this->redis->command('GET', $this->todoKey($id->value));
        return $json === null ? null : self::fromJson($json);
    }

    public function findAll(): array
    {
        $ids = $this->redis->command('ZRANGE', $this->prefix . 'ids', '0', '-1');
        if ($ids === []) {
            return [];
        }
        $keys = array_map(fn (string $id): string => $this->todoKey((int) $id), $ids);
        $values = $this->redis->command('MGET', ...$keys);
        // MGET returns null for a key that vanished between the two calls; skip it.
        return array_values(array_map(self::fromJson(...), array_filter($values, is_string(...))));
    }

    public function save(Todo $todo): void
    {
        $id = (string) $todo->id->value;
        $this->redis->transaction([
            ['SET', $this->todoKey($todo->id->value), self::toJson($todo)],
            ['ZADD', $this->prefix . 'ids', $id, $id],
        ]);
    }

    public function delete(TodoId $id): void
    {
        $this->redis->transaction([
            ['DEL', $this->todoKey($id->value)],
            ['ZREM', $this->prefix . 'ids', (string) $id->value],
        ]);
    }

    private function todoKey(int $id): string
    {
        return $this->prefix . 'todo:' . $id;
    }

    private static function toJson(Todo $todo): string
    {
        return json_encode([
            'id' => $todo->id->value,
            'title' => $todo->title->value,
            'description' => $todo->description->value,
            'completed' => $todo->completed,
            'created_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->createdAt),
            'updated_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->updatedAt),
        ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    }

    private static function fromJson(string $json): Todo
    {
        $row = json_decode($json, true, flags: JSON_THROW_ON_ERROR);
        return Todo::reconstitute(
            new TodoId((int) $row['id']),
            new Title((string) $row['title']),
            new Description((string) $row['description']),
            (bool) $row['completed'],
            (new \DateTimeImmutable($row['created_at']))->getTimestamp(),
            (new \DateTimeImmutable($row['updated_at']))->getTimestamp(),
        );
    }
}
