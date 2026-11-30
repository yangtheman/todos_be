<?php

declare(strict_types=1);

// PSR-4 autoloader: Todos\Foo\Bar -> src/Foo/Bar.php. Replaces Composer so nothing needs installing.
spl_autoload_register(static function (string $class): void {
    $prefix = 'Todos\\';
    if (!str_starts_with($class, $prefix)) {
        return;
    }
    $file = __DIR__ . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    if (is_file($file)) {
        require $file;
    }
});
