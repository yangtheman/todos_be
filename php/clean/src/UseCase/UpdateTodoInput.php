<?php

declare(strict_types=1);

namespace Todos\UseCase;

/** Partial update: a null field was absent from the request and stays unchanged. */
final readonly class UpdateTodoInput
{
    public function __construct(
        public int $id,
        public ?string $title = null,
        public ?string $description = null,
        public ?bool $completed = null,
    ) {
    }
}
