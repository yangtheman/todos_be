<?php

declare(strict_types=1);

namespace Todos\UseCase;

use Todos\Entity\Todo;

/** Port owned by the use-case layer; adapters implement it. */
interface TodoRepository
{
    public function nextId(): int;

    public function findById(int $id): ?Todo;

    /** @return list<Todo> sorted by id */
    public function findAll(): array;

    public function save(Todo $todo): void;

    public function delete(int $id): void;
}
