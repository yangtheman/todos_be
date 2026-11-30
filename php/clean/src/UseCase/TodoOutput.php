<?php

declare(strict_types=1);

namespace Todos\UseCase;

use Todos\Entity\Todo;

/** Output DTO, so callers never hold the mutable entity. */
final readonly class TodoOutput
{
    public function __construct(
        public int $id,
        public string $title,
        public string $description,
        public bool $completed,
        public int $createdAt,
        public int $updatedAt,
    ) {
    }

    public static function fromEntity(Todo $todo): self
    {
        return new self(
            $todo->id,
            $todo->title,
            $todo->description,
            $todo->completed,
            $todo->createdAt,
            $todo->updatedAt,
        );
    }
}
