<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure;

use Todos\Todo\Application\EventPublisher;
use Todos\Todo\Domain\DomainEvent;

/** Writes each event to the server log (stderr under `php -S`). A message broker would replace this. */
final class LoggingEventPublisher implements EventPublisher
{
    public function publish(DomainEvent $event): void
    {
        $name = (new \ReflectionClass($event))->getShortName();
        error_log(sprintf('event %s %s', $name, json_encode(get_object_vars($event), JSON_THROW_ON_ERROR)));
    }
}
