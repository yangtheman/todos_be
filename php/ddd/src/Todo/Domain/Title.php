<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

/** Trimmed, 1-200 characters. An invalid Title cannot be constructed. */
final readonly class Title
{
    public const int MAX = 200;

    public string $value;

    public function __construct(string $value)
    {
        $trimmed = trim($value);
        if ($trimmed === '') {
            throw new InvalidTodo('title must not be blank');
        }
        if (mb_strlen($trimmed) > self::MAX) {
            throw new InvalidTodo('title must be at most ' . self::MAX . ' characters');
        }
        $this->value = $trimmed;
    }

    public function equals(self $other): bool
    {
        return $this->value === $other->value;
    }
}
