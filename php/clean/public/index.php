<?php

declare(strict_types=1);

// Router script for `php -S` and the composition root: the only file that names every
// concrete class, and the only place that reads STORAGE. PHP runs this file from scratch
// on every request.

use Todos\Adapter\Http\Request;
use Todos\Adapter\Http\Response;
use Todos\Adapter\Http\TodoController;
use Todos\Adapter\Persistence\JsonFileTodoRepository;
use Todos\Adapter\Persistence\RedisTodoRepository;
use Todos\Adapter\Persistence\RespClient;
use Todos\Adapter\Persistence\SqliteTodoRepository;
use Todos\UseCase\CreateTodo;
use Todos\UseCase\DeleteTodo;
use Todos\UseCase\GetTodo;
use Todos\UseCase\ListTodos;
use Todos\UseCase\TodoRepository;
use Todos\UseCase\UpdateTodo;

require dirname(__DIR__) . '/bootstrap.php';

/** Picks the repository named by STORAGE. bin/serve rejects unknown values before the server starts. */
function todoRepository(): TodoRepository
{
    $root = dirname(__DIR__);
    $storage = getenv('STORAGE') ?: 'memory';
    return match ($storage) {
        'memory' => new JsonFileTodoRepository($root . '/var/todos.json'),
        'sqlite' => new SqliteTodoRepository(getenv('SQLITE_PATH') ?: $root . '/todos.db'),
        'redis' => new RedisTodoRepository(
            RespClient::connect(getenv('REDIS_URL') ?: 'redis://localhost:6380'),
            getenv('REDIS_PREFIX') ?: 'todos:php:clean:',
        ),
        default => throw new \RuntimeException("unknown STORAGE '{$storage}' (expected memory, sqlite, or redis)"),
    };
}

try {
    // Inside the try: opening SQLite or connecting to Redis can fail, and that is a 500.
    $todos = todoRepository();
    $controller = new TodoController(
        new ListTodos($todos),
        new GetTodo($todos),
        new CreateTodo($todos),
        new UpdateTodo($todos),
        new DeleteTodo($todos),
    );
    $response = $controller->handle(Request::fromGlobals());
} catch (\Throwable $e) {
    error_log((string) $e);
    $response = Response::error(500, 'internal server error');
}
$response->send();
