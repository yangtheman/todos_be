<?php

declare(strict_types=1);

namespace Todos\Adapter\Http;

use Todos\UseCase\TodoOutput;

/** Turns a use-case output DTO into the JSON shape from API.md. */
final class TodoPresenter
{
    /** @return array<string, mixed> */
    public static function present(TodoOutput $todo): array
    {
        return [
            'id' => $todo->id,
            'title' => $todo->title,
            'description' => $todo->description,
            'completed' => $todo->completed,
            'created_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->createdAt),
            'updated_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->updatedAt),
        ];
    }
}
