<?php

declare(strict_types=1);

namespace Todos\UseCase;

final readonly class CreateTodoInput
{
    public function __construct(
        public string $title,
        public string $description = '',
    ) {
    }
}
