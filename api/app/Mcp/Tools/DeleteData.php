<?php

namespace App\Mcp\Tools;

use App\Mcp\OperationKind;
use Laravel\Mcp\Server\Tools\Annotations\IsDestructive;

#[IsDestructive]
class DeleteData extends RunsOperations
{
    protected string $description = 'Deletes something. Confirm with the user first.';

    protected function kind(): OperationKind
    {
        return OperationKind::Delete;
    }
}
