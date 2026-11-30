<?php

declare(strict_types=1);

namespace Todos\UseCase;

final readonly class ListTodos
{
    public function __construct(private TodoRepository $todos)
    {
    }

    /** @return list<TodoOutput> */
    public function execute(): array
    {
        return array_map(TodoOutput::fromEntity(...), $this->todos->findAll());
    }
}
