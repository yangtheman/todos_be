<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

final class TodoNotFound extends \RuntimeException
{
    public function __construct(TodoId $id)
    {
        parent::__construct("todo {$id->value} not found");
    }
}
