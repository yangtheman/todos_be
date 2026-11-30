<?php

declare(strict_types=1);

namespace Todos\Adapter\Http;

/** Request could not be translated into a use-case input (bad JSON, wrong types, bad id). */
final class BadRequest extends \RuntimeException
{
}
