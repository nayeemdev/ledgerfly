<?php

namespace App\Mcp\Tools;

use App\Mcp\OperationKind;
use Laravel\Mcp\Server\Tools\Annotations\IsReadOnly;

#[IsReadOnly]
class ReadData extends RunsOperations
{
    protected string $description = 'Looks something up without changing anything: ledgers, accounts, transactions, budgets, bills, investments, rules, reports and more.';

    protected function kind(): OperationKind
    {
        return OperationKind::Read;
    }
}
