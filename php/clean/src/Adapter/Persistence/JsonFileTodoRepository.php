<?php

declare(strict_types=1);

namespace Todos\Adapter\Persistence;

use Todos\Entity\Todo;
use Todos\UseCase\TodoRepository;

/**
 * Stands in for an in-memory store. PHP's built-in server keeps no state between
 * requests, so todos live in one JSON file guarded by flock. bin/serve deletes the
 * file on startup, so each server launch starts empty.
 *
 * File shape: {"last_id": 3, "todos": {"1": {...}, "3": {...}}}
 */
final readonly class JsonFileTodoRepository implements TodoRepository
{
    public function __construct(private string $path)
    {
    }

    public function nextId(): int
    {
        return $this->withLock(LOCK_EX, static function (array &$data): int {
            return ++$data['last_id'];
        });
    }

    public function findById(int $id): ?Todo
    {
        $row = $this->withLock(LOCK_SH, static fn (array &$data): ?array => $data['todos'][$id] ?? null);
        return $row === null ? null : self::toEntity($row);
    }

    public function findAll(): array
    {
        $rows = $this->withLock(LOCK_SH, static fn (array &$data): array => $data['todos']);
        ksort($rows);
        return array_values(array_map(self::toEntity(...), $rows));
    }

    public function save(Todo $todo): void
    {
        $this->withLock(LOCK_EX, static function (array &$data) use ($todo): void {
            $data['todos'][$todo->id] = [
                'id' => $todo->id,
                'title' => $todo->title,
                'description' => $todo->description,
                'completed' => $todo->completed,
                'created_at' => $todo->createdAt,
                'updated_at' => $todo->updatedAt,
            ];
        });
    }

    public function delete(int $id): void
    {
        $this->withLock(LOCK_EX, static function (array &$data) use ($id): void {
            unset($data['todos'][$id]);
        });
    }

    /** @param array<string, mixed> $row */
    private static function toEntity(array $row): Todo
    {
        return new Todo(
            $row['id'],
            $row['title'],
            $row['description'],
            $row['completed'],
            $row['created_at'],
            $row['updated_at'],
        );
    }

    /**
     * Opens the file, takes the lock, runs $fn on the decoded data, and writes the
     * data back when holding an exclusive lock.
     */
    private function withLock(int $lock, \Closure $fn): mixed
    {
        $dir = dirname($this->path);
        if (!is_dir($dir) && !mkdir($dir, 0777, true) && !is_dir($dir)) {
            throw new \RuntimeException("cannot create {$dir}");
        }
        $handle = fopen($this->path, 'c+') ?: throw new \RuntimeException("cannot open {$this->path}");
        try {
            if (!flock($handle, $lock)) {
                throw new \RuntimeException("cannot lock {$this->path}");
            }
            $raw = stream_get_contents($handle);
            $data = $raw === '' || $raw === false
                ? ['last_id' => 0, 'todos' => []]
                : json_decode($raw, true, flags: JSON_THROW_ON_ERROR);

            $result = $fn($data);

            if ($lock === LOCK_EX) {
                ftruncate($handle, 0);
                rewind($handle);
                fwrite($handle, json_encode($data, JSON_THROW_ON_ERROR));
                fflush($handle);
            }
            return $result;
        } finally {
            flock($handle, LOCK_UN);
            fclose($handle);
        }
    }
}
