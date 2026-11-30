<?php

declare(strict_types=1);

// Router script for `php -S`. Wires the todo context's infrastructure to its application
// service, and is the only place that reads STORAGE. PHP runs this file from scratch on
// every request.

use Todos\Todo\Application\TodoApplicationService;
use Todos\Todo\Domain\TodoRepository;
use Todos\Todo\Infrastructure\Http\Request;
use Todos\Todo\Infrastructure\Http\Response;
use Todos\Todo\Infrastructure\Http\TodoController;
use Todos\Todo\Infrastructure\LoggingEventPublisher;
use Todos\Todo\Infrastructure\Persistence\JsonFileTodoRepository;
use Todos\Todo\Infrastructure\Persistence\RedisTodoRepository;
use Todos\Todo\Infrastructure\Persistence\RespClient;
use Todos\Todo\Infrastructure\Persistence\SqliteTodoRepository;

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
            getenv('REDIS_PREFIX') ?: 'todos:php:ddd:',
        ),
        default => throw new \RuntimeException("unknown STORAGE '{$storage}' (expected memory, sqlite, or redis)"),
    };
}

try {
    // Inside the try: opening SQLite or connecting to Redis can fail, and that is a 500.
    $service = new TodoApplicationService(todoRepository(), new LoggingEventPublisher());
    $controller = new TodoController($service);
    $response = $controller->handle(Request::fromGlobals());
} catch (\Throwable $e) {
    error_log((string) $e);
    $response = Response::error(500, 'internal server error');
}
$response->send();
