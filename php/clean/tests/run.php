<?php

declare(strict_types=1);

// Plain-PHP test runner: `php tests/run.php`. Exits non-zero on any failure.

use Todos\Adapter\Persistence\JsonFileTodoRepository;
use Todos\Adapter\Persistence\RedisTodoRepository;
use Todos\Adapter\Persistence\RespClient;
use Todos\Adapter\Persistence\SqliteTodoRepository;
use Todos\Entity\Todo;
use Todos\Entity\ValidationError;
use Todos\UseCase\CreateTodo;
use Todos\UseCase\CreateTodoInput;
use Todos\UseCase\TodoNotFound;
use Todos\UseCase\TodoRepository;
use Todos\UseCase\UpdateTodo;
use Todos\UseCase\UpdateTodoInput;

require dirname(__DIR__) . '/bootstrap.php';

$failures = 0;

function check(string $name, bool $condition): void
{
    global $failures;
    echo ($condition ? '  ok   ' : '  FAIL ') . $name . PHP_EOL;
    if (!$condition) {
        $failures++;
    }
}

/** @param class-string<\Throwable> $class */
function throws(string $class, callable $fn): bool
{
    try {
        $fn();
    } catch (\Throwable $e) {
        return $e instanceof $class;
    }
    return false;
}

/** Test double for the port; a plain array works here because the test is one process. */
function memoryRepository(): TodoRepository
{
    return new class implements TodoRepository {
        private int $lastId = 0;
        /** @var array<int, Todo> */
        private array $todos = [];

        public function nextId(): int
        {
            return ++$this->lastId;
        }

        public function findById(int $id): ?Todo
        {
            return $this->todos[$id] ?? null;
        }

        public function findAll(): array
        {
            ksort($this->todos);
            return array_values($this->todos);
        }

        public function save(Todo $todo): void
        {
            $this->todos[$todo->id] = $todo;
        }

        public function delete(int $id): void
        {
            unset($this->todos[$id]);
        }
    };
}

echo "Entity\\Todo\n";
$todo = Todo::create(1, '  Buy milk  ', '', 100);
check('create trims title', $todo->title === 'Buy milk');
check('create defaults completed to false', $todo->completed === false);
check('create sets both timestamps', $todo->createdAt === 100 && $todo->updatedAt === 100);
check('blank title rejected', throws(ValidationError::class, fn () => Todo::create(1, '   ', '', 0)));
check('200-char title accepted', Todo::create(1, str_repeat('a', 200), '', 0)->title === str_repeat('a', 200));
check('201-char title rejected', throws(ValidationError::class, fn () => Todo::create(1, str_repeat('a', 201), '', 0)));
check('2001-char description rejected', throws(ValidationError::class, fn () => Todo::create(1, 'x', str_repeat('d', 2001), 0)));

$todo->update(null, null, true, 200);
check('update completed only', $todo->completed && $todo->title === 'Buy milk');
check('update bumps updatedAt', $todo->updatedAt === 200 && $todo->createdAt === 100);
check('update rejects blank title', throws(ValidationError::class, fn () => $todo->update('', null, null, 300)));

echo "UseCase\\CreateTodo + UpdateTodo\n";
$repo = memoryRepository();
$create = new CreateTodo($repo);
$update = new UpdateTodo($repo);

$first = $create->execute(new CreateTodoInput('Walk dog', 'around the block'));
check('first id is 1', $first->id === 1);
check('invalid create rejected', throws(ValidationError::class, fn () => $create->execute(new CreateTodoInput(' '))));
check('invalid create does not consume an id', $create->execute(new CreateTodoInput('Second'))->id === 2);

$done = $update->execute(new UpdateTodoInput(1, completed: true));
check('update marks completed', $done->completed === true);
check('update keeps other fields', $done->title === 'Walk dog' && $done->description === 'around the block');
check('update missing id -> TodoNotFound', throws(TodoNotFound::class, fn () => $update->execute(new UpdateTodoInput(99, completed: true))));

/**
 * Checks any TodoRepository adapter against the port's contract. $open returns a new
 * repository over the same storage each time; a second call stands in for a server restart.
 */
function repositoryContract(\Closure $open): void
{
    $repo = $open();
    check('empty store lists nothing', $repo->findAll() === []);
    check('missing id -> null', $repo->findById(1) === null);

    $first = $repo->nextId();
    $second = $repo->nextId();
    check('nextId starts at 1 and increments', $first === 1 && $second === 2);

    $a = new Todo($first, 'Buy milk', "2% please, caf\u{e9}", false, 1_700_000_000, 1_700_000_000);
    $b = new Todo($second, 'Walk dog', '', true, 1_700_000_100, 1_700_000_200);
    $repo->save($b);
    $repo->save($a);
    $loaded = $repo->findById(2);
    check('save + findById round-trips every field', $loaded !== null
        && $loaded->id === 2
        && $loaded->title === 'Walk dog'
        && $loaded->description === ''
        && $loaded->completed === true
        && $loaded->createdAt === 1_700_000_100
        && $loaded->updatedAt === 1_700_000_200);
    check('findAll sorted by id', array_map(static fn (Todo $t): int => $t->id, $repo->findAll()) === [1, 2]);

    $a->update('Buy oat milk', null, true, 1_700_000_300);
    $repo->save($a);
    $reloaded = $repo->findById(1);
    check('save overwrites an existing todo', $reloaded?->title === 'Buy oat milk'
        && $reloaded->completed === true
        && $reloaded->description === "2% please, caf\u{e9}"
        && $reloaded->createdAt === 1_700_000_000
        && $reloaded->updatedAt === 1_700_000_300);

    $repo->delete(2);
    $repo->delete(99);
    check('delete removes the todo, missing id is a no-op', $repo->findById(2) === null && count($repo->findAll()) === 1);

    $restarted = $open();
    check('data survives a new connection', $restarted->findById(1)?->title === 'Buy oat milk');
    check('ids not reused after delete + restart', $restarted->nextId() === 3);
}

$tmp = sys_get_temp_dir() . '/todos-php-clean-test-' . bin2hex(random_bytes(4));

echo "Adapter\\Persistence\\JsonFileTodoRepository\n";
repositoryContract(static fn (): TodoRepository => new JsonFileTodoRepository($tmp . '.json'));
@unlink($tmp . '.json');

echo "Adapter\\Persistence\\SqliteTodoRepository\n";
if (!extension_loaded('pdo_sqlite')) {
    echo "  skip pdo_sqlite extension not loaded\n";
} else {
    try {
        repositoryContract(static fn (): TodoRepository => new SqliteTodoRepository($tmp . '.db'));
    } finally {
        @unlink($tmp . '.db');
    }
}

echo "Adapter\\Persistence\\RedisTodoRepository\n";
$redisUrl = getenv('REDIS_URL') ?: 'redis://localhost:6380';
try {
    $probe = RespClient::connect($redisUrl, 0.5);
    $probe->command('PING');
} catch (\RuntimeException) {
    $probe = null;
}
if ($probe === null) {
    echo "  skip Redis not reachable at {$redisUrl}\n";
} else {
    // Random prefix so the test never touches a running server's keys.
    $prefix = 'todos:php:clean:test:' . bin2hex(random_bytes(4)) . ':';
    try {
        repositoryContract(static fn (): TodoRepository => new RedisTodoRepository(RespClient::connect($redisUrl), $prefix));
    } finally {
        $probe->command('DEL', "{$prefix}next_id", "{$prefix}ids", "{$prefix}todo:1", "{$prefix}todo:2", "{$prefix}todo:3");
    }
}

echo $failures === 0 ? "all passed\n" : "{$failures} failed\n";
exit($failures === 0 ? 0 : 1);
