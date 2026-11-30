<?php

declare(strict_types=1);

namespace Todos\UseCase;

final class TodoNotFound extends \RuntimeException
{
    public function __construct(int $id)
    {
        parent::__construct("todo {$id} not found");
    }
}
