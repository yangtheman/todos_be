<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure\Http;

final readonly class Response
{
    /** @param array<mixed>|null $body JSON payload; null sends an empty body */
    public function __construct(
        public int $status,
        public ?array $body = null,
    ) {
    }

    public static function error(int $status, string $message): self
    {
        return new self($status, ['error' => $message]);
    }

    public function send(): void
    {
        http_response_code($this->status);
        if ($this->body === null) {
            return;
        }
        header('Content-Type: application/json');
        echo json_encode($this->body, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    }
}
