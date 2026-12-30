<?php

namespace App\Mcp\Tools;

use App\Mcp\OperationKind;

class SaveData extends RunsOperations
{
    protected string $description = 'Adds or changes something, e.g. records a transaction, sets a budget or edits a rule.';

    protected function kind(): OperationKind
    {
        return OperationKind::Save;
    }
}
