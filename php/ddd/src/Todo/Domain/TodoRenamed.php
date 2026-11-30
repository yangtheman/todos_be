<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

final readonly class TodoRenamed implements DomainEvent
{
    public function __construct(
        public int $todoId,
        public string $title,
        public int $occurredAt,
    ) {
    }
}
