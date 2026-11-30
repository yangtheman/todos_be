<?php

declare(strict_types=1);

// Plain-PHP test runner: `php tests/run.php`. Exits non-zero on any failure.

use Todos\Todo\Application\EventPublisher;
use Todos\Todo\Application\TodoApplicationService;
use Todos\Todo\Domain\Description;
use Todos\Todo\Domain\DomainEvent;
use Todos\Todo\Domain\InvalidTodo;
use Todos\Todo\Domain\Title;
use Todos\Todo\Domain\Todo;
use Todos\Todo\Domain\TodoCompleted;
use Todos\Todo\Domain\TodoCreated;
use Todos\Todo\Domain\TodoDeleted;
use Todos\Todo\Domain\TodoId;
use Todos\Todo\Domain\TodoNotFound;
use Todos\Todo\Domain\TodoRenamed;
use Todos\Todo\Domain\TodoReopened;
use Todos\Todo\Domain\TodoRepository;
use Todos\Todo\Infrastructure\Persistence\JsonFileTodoRepository;
use Todos\Todo\Infrastructure\Persistence\RedisTodoRepository;
use Todos\Todo\Infrastructure\Persistence\RespClient;
use Todos\Todo\Infrastructure\Persistence\SqliteTodoRepository;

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

/** @param list<DomainEvent> $events @return list<string> */
function eventNames(array $events): array
{
    return array_map(static fn (DomainEvent $e): string => $e::class, $events);
}

echo "Value objects\n";
check('Title trims', (new Title('  Buy milk  '))->value === 'Buy milk');
check('Title rejects blank', throws(InvalidTodo::class, fn () => new Title('   ')));
check('Title accepts 200 chars', (new Title(str_repeat('a', 200)))->value === str_repeat('a', 200));
check('Title rejects 201 chars', throws(InvalidTodo::class, fn () => new Title(str_repeat('a', 201))));
check('Description defaults to empty', (new Description())->value === '');
check('Description rejects 2001 chars', throws(InvalidTodo::class, fn () => new Description(str_repeat('d', 2001))));
check('TodoId rejects 0', throws(InvalidTodo::class, fn () => new TodoId(0)));

echo "Todo aggregate\n";
$todo = Todo::create(new TodoId(1), new Title('Buy milk'), new Description(), 100);
check('create starts not completed', $todo->completed === false);
check('create records TodoCreated', eventNames($todo->pullEvents()) === [TodoCreated::class]);
check('pullEvents clears events', $todo->pullEvents() === []);

$todo->complete(200);
$todo->complete(300);
check('complete records TodoCompleted once', eventNames($todo->pullEvents()) === [TodoCompleted::class]);
check('complete bumps updatedAt only on change', $todo->completed && $todo->updatedAt === 200);

$todo->reopen(400);
check('reopen records TodoReopened', eventNames($todo->pullEvents()) === [TodoReopened::class] && !$todo->completed);

$todo->rename(new Title('Buy oat milk'), 500);
check('rename records TodoRenamed', eventNames($todo->pullEvents()) === [TodoRenamed::class]);
check('rename changes title', $todo->title->value === 'Buy oat milk');

$todo->delete(600);
check('delete records TodoDeleted', eventNames($todo->pullEvents()) === [TodoDeleted::class]);

echo "TodoApplicationService\n";
$repo = new class implements TodoRepository {
    private int $lastId = 0;
    /** @var array<int, Todo> */
    private array $todos = [];

    public function nextId(): TodoId
    {
        return new TodoId(++$this->lastId);
    }

    public function findById(TodoId $id): ?Todo
    {
        return $this->todos[$id->value] ?? null;
    }

    public function findAll(): array
    {
        ksort($this->todos);
        return array_values($this->todos);
    }

    public function save(Todo $todo): void
    {
        $this->todos[$todo->id->value] = $todo;
    }

    public function delete(TodoId $id): void
    {
        unset($this->todos[$id->value]);
    }
};
$publisher = new class implements EventPublisher {
    /** @var list<DomainEvent> */
    public array $published = [];

    public function publish(DomainEvent $event): void
    {
        $this->published[] = $event;
    }
};
$service = new TodoApplicationService($repo, $publisher);

$created = $service->createTodo('Walk dog', 'around the block');
check('first id is 1', $created->id->value === 1);
check('create publishes TodoCreated', eventNames($publisher->published) === [TodoCreated::class]);
check('invalid create rejected', throws(InvalidTodo::class, fn () => $service->createTodo(' ')));
check('invalid create does not consume an id', $service->createTodo('Second')->id->value === 2);

$publisher->published = [];
$done = $service->updateTodo(1, null, null, true);
check('completed:true becomes complete()', $done->completed === true);
check('update publishes TodoCompleted', eventNames($publisher->published) === [TodoCompleted::class]);
check('update keeps other fields', $done->title->value === 'Walk dog' && $done->description->value === 'around the block');

$publisher->published = [];
check('bad title leaves todo unchanged', throws(InvalidTodo::class, fn () => $service->updateTodo(1, '', null, false))
    && $service->getTodo(1)->completed === true
    && $publisher->published === []);
check('update missing id -> TodoNotFound', throws(TodoNotFound::class, fn () => $service->updateTodo(99, null, null, true)));

$service->deleteTodo(1);
check('delete publishes TodoDeleted', eventNames($publisher->published) === [TodoDeleted::class]);
check('deleted todo is gone', throws(TodoNotFound::class, fn () => $service->getTodo(1)));

/**
 * Checks any TodoRepository adapter against the domain's contract. $open returns a new
 * repository over the same storage each time; a second call stands in for a server restart.
 */
function repositoryContract(\Closure $open): void
{
    $repo = $open();
    check('empty store lists nothing', $repo->findAll() === []);
    check('missing id -> null', $repo->findById(new TodoId(1)) === null);

    $first = $repo->nextId();
    $second = $repo->nextId();
    check('nextId starts at 1 and increments', $first->value === 1 && $second->value === 2);

    $a = Todo::reconstitute($first, new Title('Buy milk'), new Description("2% please, caf\u{e9}"), false, 1_700_000_000, 1_700_000_000);
    $b = Todo::reconstitute($second, new Title('Walk dog'), new Description(), true, 1_700_000_100, 1_700_000_200);
    $repo->save($b);
    $repo->save($a);
    $loaded = $repo->findById(new TodoId(2));
    check('save + findById round-trips every field', $loaded !== null
        && $loaded->id->value === 2
        && $loaded->title->value === 'Walk dog'
        && $loaded->description->value === ''
        && $loaded->completed === true
        && $loaded->createdAt === 1_700_000_100
        && $loaded->updatedAt === 1_700_000_200);
    check('loading records no events', $loaded?->pullEvents() === []);
    check('findAll sorted by id', array_map(static fn (Todo $t): int => $t->id->value, $repo->findAll()) === [1, 2]);

    $a->rename(new Title('Buy oat milk'), 1_700_000_300);
    $a->complete(1_700_000_300);
    $repo->save($a);
    $reloaded = $repo->findById(new TodoId(1));
    check('save overwrites an existing aggregate', $reloaded?->title->value === 'Buy oat milk'
        && $reloaded->completed === true
        && $reloaded->description->value === "2% please, caf\u{e9}"
        && $reloaded->createdAt === 1_700_000_000
        && $reloaded->updatedAt === 1_700_000_300);

    $repo->delete(new TodoId(2));
    $repo->delete(new TodoId(99));
    check('delete removes the aggregate, missing id is a no-op', $repo->findById(new TodoId(2)) === null && count($repo->findAll()) === 1);

    $restarted = $open();
    check('data survives a new connection', $restarted->findById(new TodoId(1))?->title->value === 'Buy oat milk');
    check('ids not reused after delete + restart', $restarted->nextId()->value === 3);
}

$tmp = sys_get_temp_dir() . '/todos-php-ddd-test-' . bin2hex(random_bytes(4));

echo "Infrastructure\\Persistence\\JsonFileTodoRepository\n";
repositoryContract(static fn (): TodoRepository => new JsonFileTodoRepository($tmp . '.json'));
@unlink($tmp . '.json');

echo "Infrastructure\\Persistence\\SqliteTodoRepository\n";
if (!extension_loaded('pdo_sqlite')) {
    echo "  skip pdo_sqlite extension not loaded\n";
} else {
    try {
        repositoryContract(static fn (): TodoRepository => new SqliteTodoRepository($tmp . '.db'));
    } finally {
        @unlink($tmp . '.db');
    }
}

echo "Infrastructure\\Persistence\\RedisTodoRepository\n";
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
    $prefix = 'todos:php:ddd:test:' . bin2hex(random_bytes(4)) . ':';
    try {
        repositoryContract(static fn (): TodoRepository => new RedisTodoRepository(RespClient::connect($redisUrl), $prefix));
    } finally {
        $probe->command('DEL', "{$prefix}next_id", "{$prefix}ids", "{$prefix}todo:1", "{$prefix}todo:2", "{$prefix}todo:3");
    }
}

echo $failures === 0 ? "all passed\n" : "{$failures} failed\n";
exit($failures === 0 ? 0 : 1);
