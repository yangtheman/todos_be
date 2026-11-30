<?php

declare(strict_types=1);

namespace Todos\UseCase;

final readonly class UpdateTodo
{
    public function __construct(private TodoRepository $todos)
    {
    }

    public function execute(UpdateTodoInput $input): TodoOutput
    {
        $todo = $this->todos->findById($input->id) ?? throw new TodoNotFound($input->id);
        $todo->update($input->title, $input->description, $input->completed, time());
        $this->todos->save($todo);
        return TodoOutput::fromEntity($todo);
    }
}
