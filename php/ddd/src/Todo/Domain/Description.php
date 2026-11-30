<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

/** Free text, 0-2000 characters, stored as given. */
final readonly class Description
{
    public const int MAX = 2000;

    public function __construct(public string $value = '')
    {
        if (mb_strlen($value) > self::MAX) {
            throw new InvalidTodo('description must be at most ' . self::MAX . ' characters');
        }
    }

    public function equals(self $other): bool
    {
        return $this->value === $other->value;
    }
}
