<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

/** Marker for facts the Todo aggregate records. Events carry plain values so they serialize as-is. */
interface DomainEvent
{
}
