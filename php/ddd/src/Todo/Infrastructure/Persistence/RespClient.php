<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure\Persistence;

/**
 * Minimal Redis client: RESP2 over a plain TCP socket, enough for RedisTodoRepository.
 * It exists to keep this project dependency-free; production code would use the phpredis
 * extension or Predis. One connection per PHP request, closed when the object is destroyed.
 */
final class RespClient
{
    /** @var resource */
    private $socket;

    /** @param resource $socket */
    private function __construct($socket)
    {
        $this->socket = $socket;
    }

    /** Connects to redis://[[user]:password@]host[:port][/db]. */
    public static function connect(string $url, float $timeout = 2.0): self
    {
        $parts = parse_url($url);
        if ($parts === false || ($parts['scheme'] ?? '') !== 'redis') {
            throw new \InvalidArgumentException("unsupported Redis URL: {$url} (expected redis://host:port)");
        }
        $host = $parts['host'] ?? 'localhost';
        $port = $parts['port'] ?? 6379;

        // @ silences the PHP warning; the failure is reported by the exception below instead.
        $socket = @stream_socket_client("tcp://{$host}:{$port}", $errno, $errstr, $timeout);
        if ($socket === false) {
            throw new \RuntimeException("redis: cannot connect to {$host}:{$port}: {$errstr}");
        }
        stream_set_timeout($socket, 5);

        $client = new self($socket);
        if (isset($parts['pass'])) {
            $user = urldecode($parts['user'] ?? '');
            $password = urldecode($parts['pass']);
            if ($user === '') {
                $client->command('AUTH', $password);
            } else {
                $client->command('AUTH', $user, $password);
            }
        }
        $db = trim($parts['path'] ?? '', '/');
        if ($db !== '') {
            $client->command('SELECT', $db);
        }
        return $client;
    }

    public function __destruct()
    {
        if (is_resource($this->socket)) {
            fclose($this->socket);
        }
    }

    /**
     * Sends one command and returns the reply: string, int, null, or a list of those.
     * An error reply throws.
     */
    public function command(string ...$args): mixed
    {
        $this->write($args);
        $reply = $this->readReply();
        if ($reply instanceof \RuntimeException) {
            throw $reply;
        }
        return $reply;
    }

    /**
     * Runs the commands inside MULTI/EXEC so Redis applies them together.
     *
     * @param list<list<string>> $commands
     * @return list<mixed> one reply per command
     */
    public function transaction(array $commands): array
    {
        $this->command('MULTI');
        try {
            foreach ($commands as $args) {
                $this->command(...$args); // each reply is +QUEUED
            }
        } catch (\RuntimeException $e) {
            $this->command('DISCARD');
            throw $e;
        }
        $replies = $this->command('EXEC');
        if (!is_array($replies)) {
            throw new \RuntimeException('redis: transaction aborted');
        }
        foreach ($replies as $reply) {
            if ($reply instanceof \RuntimeException) {
                throw $reply;
            }
        }
        return $replies;
    }

    /** @param list<string> $args */
    private function write(array $args): void
    {
        $payload = '*' . count($args) . "\r\n";
        foreach ($args as $arg) {
            $payload .= '$' . strlen($arg) . "\r\n" . $arg . "\r\n";
        }
        $total = strlen($payload);
        $written = 0;
        while ($written < $total) {
            $n = fwrite($this->socket, substr($payload, $written));
            if ($n === false || $n === 0) {
                throw new \RuntimeException('redis: write failed');
            }
            $written += $n;
        }
    }

    /**
     * Reads one reply. Error replies are returned, not thrown, so an error inside an EXEC
     * array does not leave the rest of the array unread on the socket.
     */
    private function readReply(): mixed
    {
        $line = fgets($this->socket);
        if ($line === false || !str_ends_with($line, "\r\n")) {
            throw new \RuntimeException('redis: connection closed or timed out');
        }
        $type = $line[0];
        $payload = substr($line, 1, -2);
        return match ($type) {
            '+' => $payload,
            '-' => new \RuntimeException("redis: {$payload}"),
            ':' => (int) $payload,
            '$' => $this->readBulk((int) $payload),
            '*' => $this->readArray((int) $payload),
            default => throw new \RuntimeException("redis: unexpected reply type '{$type}'"),
        };
    }

    private function readBulk(int $length): ?string
    {
        if ($length < 0) {
            return null;
        }
        $data = '';
        $remaining = $length + 2; // payload plus trailing \r\n
        while ($remaining > 0) {
            $chunk = fread($this->socket, $remaining);
            if ($chunk === false || $chunk === '') {
                throw new \RuntimeException('redis: connection closed or timed out');
            }
            $data .= $chunk;
            $remaining -= strlen($chunk);
        }
        return substr($data, 0, $length);
    }

    /** @return list<mixed>|null */
    private function readArray(int $count): ?array
    {
        if ($count < 0) {
            return null;
        }
        $items = [];
        for ($i = 0; $i < $count; $i++) {
            $items[] = $this->readReply();
        }
        return $items;
    }
}
