<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure\Http;

use Todos\Todo\Application\TodoApplicationService;
use Todos\Todo\Domain\InvalidTodo;
use Todos\Todo\Domain\Todo;
use Todos\Todo\Domain\TodoNotFound;

/** HTTP interface of the todo context: routes, parses JSON, calls the application service, serializes aggregates. */
final readonly class TodoController
{
    public function __construct(private TodoApplicationService $service)
    {
    }

    public function handle(Request $request): Response
    {
        try {
            return $this->route($request);
        } catch (BadRequest | InvalidTodo $e) {
            return Response::error(400, $e->getMessage());
        } catch (TodoNotFound $e) {
            return Response::error(404, $e->getMessage());
        }
    }

    private function route(Request $request): Response
    {
        if ($request->path === '/todos') {
            return match ($request->method) {
                'GET' => new Response(200, array_map(self::present(...), $this->service->listTodos())),
                'POST' => $this->create($request),
                default => Response::error(405, 'method not allowed'),
            };
        }
        if (preg_match('#^/todos/([^/]+)$#D', $request->path, $matches) === 1) {
            $id = self::parseId($matches[1]);
            return match ($request->method) {
                'GET' => new Response(200, self::present($this->service->getTodo($id))),
                'PATCH' => $this->update($id, $request),
                'DELETE' => $this->delete($id),
                default => Response::error(405, 'method not allowed'),
            };
        }
        return Response::error(404, 'not found');
    }

    private function create(Request $request): Response
    {
        $data = self::decodeObject($request->body);
        if (!array_key_exists('title', $data)) {
            throw new BadRequest('title is required');
        }
        $todo = $this->service->createTodo(
            self::stringField($data, 'title'),
            array_key_exists('description', $data) ? self::stringField($data, 'description') : '',
        );
        return new Response(201, self::present($todo));
    }

    private function update(int $id, Request $request): Response
    {
        $data = self::decodeObject($request->body);
        // array_key_exists tells "field absent" (no change requested) apart from a present value.
        $todo = $this->service->updateTodo(
            $id,
            array_key_exists('title', $data) ? self::stringField($data, 'title') : null,
            array_key_exists('description', $data) ? self::stringField($data, 'description') : null,
            array_key_exists('completed', $data) ? self::boolField($data, 'completed') : null,
        );
        return new Response(200, self::present($todo));
    }

    private function delete(int $id): Response
    {
        $this->service->deleteTodo($id);
        return new Response(204);
    }

    /** @return array<string, mixed> */
    private static function present(Todo $todo): array
    {
        return [
            'id' => $todo->id->value,
            'title' => $todo->title->value,
            'description' => $todo->description->value,
            'completed' => $todo->completed,
            'created_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->createdAt),
            'updated_at' => gmdate('Y-m-d\TH:i:s\Z', $todo->updatedAt),
        ];
    }

    private static function parseId(string $raw): int
    {
        // Digits only, no leading zero (rejects "abc", "0", "-1"); filter_var rejects values above PHP_INT_MAX.
        $id = preg_match('/^[1-9]\d*$/D', $raw) === 1 ? filter_var($raw, FILTER_VALIDATE_INT) : false;
        if ($id === false) {
            throw new BadRequest('id must be a positive integer');
        }
        return $id;
    }

    /** @return array<string, mixed> */
    private static function decodeObject(string $body): array
    {
        try {
            // Decode without the assoc flag so "{}" (stdClass) and "[]" (array) stay distinguishable.
            $decoded = json_decode($body, flags: JSON_THROW_ON_ERROR);
        } catch (\JsonException) {
            throw new BadRequest('malformed JSON');
        }
        if (!$decoded instanceof \stdClass) {
            throw new BadRequest('body must be a JSON object');
        }
        return get_object_vars($decoded);
    }

    /** @param array<string, mixed> $data */
    private static function stringField(array $data, string $key): string
    {
        if (!is_string($data[$key])) {
            throw new BadRequest("{$key} must be a string");
        }
        return $data[$key];
    }

    /** @param array<string, mixed> $data */
    private static function boolField(array $data, string $key): bool
    {
        if (!is_bool($data[$key])) {
            throw new BadRequest("{$key} must be a boolean");
        }
        return $data[$key];
    }
}
