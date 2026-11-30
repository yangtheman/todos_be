<?php

declare(strict_types=1);

namespace Todos\Todo\Application;

use Todos\Todo\Domain\DomainEvent;

interface EventPublisher
{
    public function publish(DomainEvent $event): void;
}
