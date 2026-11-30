<?php

declare(strict_types=1);

namespace Todos\Todo\Infrastructure\Http;

/** Request could not be translated into an application-service call (bad JSON, wrong types, bad id). */
final class BadRequest extends \RuntimeException
{
}
