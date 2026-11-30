<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

final readonly class TodoId
{
    public function __construct(public int $value)
    {
        if ($value < 1) {
            throw new InvalidTodo('id must be a positive integer');
        }
    }

    public function equals(self $other): bool
    {
        return $this->value === $other->value;
    }
}
