<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

final readonly class TodoCompleted implements DomainEvent
{
    public function __construct(
        public int $todoId,
        public int $occurredAt,
    ) {
    }
}
