<?php

declare(strict_types=1);

namespace Todos\Entity;

/**
 * Todo entity with its business rules. Knows nothing about HTTP, JSON, or storage.
 * Timestamps are Unix seconds; formatting is the presenter's job.
 */
final class Todo
{
    public const int TITLE_MAX = 200;
    public const int DESCRIPTION_MAX = 2000;

    public function __construct(
        public readonly int $id,
        public private(set) string $title,
        public private(set) string $description,
        public private(set) bool $completed,
        public readonly int $createdAt,
        public private(set) int $updatedAt,
    ) {
    }

    public static function create(int $id, string $title, string $description, int $now): self
    {
        return new self($id, self::validTitle($title), self::validDescription($description), false, $now, $now);
    }

    /** Applies a partial update; null means "leave unchanged". */
    public function update(?string $title, ?string $description, ?bool $completed, int $now): void
    {
        if ($title !== null) {
            $this->title = self::validTitle($title);
        }
        if ($description !== null) {
            $this->description = self::validDescription($description);
        }
        if ($completed !== null) {
            $this->completed = $completed;
        }
        $this->updatedAt = $now;
    }

    public static function validTitle(string $title): string
    {
        $trimmed = trim($title);
        if ($trimmed === '') {
            throw new ValidationError('title must not be blank');
        }
        if (mb_strlen($trimmed) > self::TITLE_MAX) {
            throw new ValidationError('title must be at most ' . self::TITLE_MAX . ' characters');
        }
        return $trimmed;
    }

    public static function validDescription(string $description): string
    {
        if (mb_strlen($description) > self::DESCRIPTION_MAX) {
            throw new ValidationError('description must be at most ' . self::DESCRIPTION_MAX . ' characters');
        }
        return $description;
    }
}
