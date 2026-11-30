<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

/** A value object or aggregate rule was violated. */
final class InvalidTodo extends \DomainException
{
}
