<?php

declare(strict_types=1);

namespace Todos\UseCase;

final readonly class DeleteTodo
{
    public function __construct(private TodoRepository $todos)
    {
    }

    public function execute(int $id): void
    {
        if ($this->todos->findById($id) === null) {
            throw new TodoNotFound($id);
        }
        $this->todos->delete($id);
    }
}
