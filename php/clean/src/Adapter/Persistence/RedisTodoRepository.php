<?php

declare(strict_types=1);

namespace Todos\Adapter\Persistence;

use Todos\Entity\Todo;
use Todos\UseCase\TodoRepository;

/**
 * TodoRepository backed by Redis, key layout from API.md:
 *
 *   <prefix>next_id     string      INCR allocates an id; never decremented, so ids are not reused
 *   <prefix>todo:<id>   string      the todo as JSON, same shape as the API resource
 *   <prefix>ids         sorted set  member and score = id, so ZRANGE returns id order
 *
 * The entity <-> JSON mapping lives here; the entity has no idea it is being serialized.
 */
final readonly class RedisTodoRepository implements TodoRepository
{
    public function __construct(
        private RespClient $redis,
        private string $prefix,
    ) {
    }

    public function nextId(): int
    {
        return $this->redis->command('INCR', $this->prefix . 'next_id');
    }

    public function findById(int $id): ?Todo
    {
        $json = $this->redis->command('GET', $this->todoKey($id));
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
        $id = (string) $todo->id;
        $this->redis->transaction([
            ['SET', $this->todoKey($todo->id), self::toJson($todo)],
            ['ZADD', $this->prefix . 'ids', $id, $id],
        ]);
    }

    public function delete(int $id): void
    {
        $this->redis->transaction([
            ['DEL', $this->todoKey($id)],
            ['ZREM', $this->prefix . 'ids', (string) $id],
        ]);
    }

    private function todoKey(int $id): string
    {
        return $this->prefix . 'todo:' . $id;
    }

    private static function toJson(Todo $todo): string
    {
        return json_encode([
            'id' => $todo->id,
            'title' => $todo->title,
            'description' => $todo->description,
            'completed' => $todo->completed,
            'created_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->createdAt),
            'updated_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->updatedAt),
        ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    }

    private static function fromJson(string $json): Todo
    {
        $row = json_decode($json, true, flags: JSON_THROW_ON_ERROR);
        return new Todo(
            (int) $row['id'],
            (string) $row['title'],
            (string) $row['description'],
            (bool) $row['completed'],
            (new \DateTimeImmutable($row['created_at']))->getTimestamp(),
            (new \DateTimeImmutable($row['updated_at']))->getTimestamp(),
        );
    }
}
