<?php

declare(strict_types=1);

namespace Todos\UseCase;

use Todos\Entity\Todo;

final readonly class CreateTodo
{
    public function __construct(private TodoRepository $todos)
    {
    }

    public function execute(CreateTodoInput $input): TodoOutput
    {
        // Validate before taking an id so a rejected request does not consume one.
        $title = Todo::validTitle($input->title);
        $description = Todo::validDescription($input->description);
        $todo = Todo::create($this->todos->nextId(), $title, $description, time());
        $this->todos->save($todo);
        return TodoOutput::fromEntity($todo);
    }
}
