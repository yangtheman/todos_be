<?php

declare(strict_types=1);

namespace Todos\UseCase;

final readonly class GetTodo
{
    public function __construct(private TodoRepository $todos)
    {
    }

    public function execute(int $id): TodoOutput
    {
        $todo = $this->todos->findById($id) ?? throw new TodoNotFound($id);
        return TodoOutput::fromEntity($todo);
    }
}
