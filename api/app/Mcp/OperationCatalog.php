<?php

namespace App\Mcp;

use App\Mcp\Operations\AccountOperations;
use App\Mcp\Operations\AutomationOperations;
use App\Mcp\Operations\InvestmentOperations;
use App\Mcp\Operations\LedgerOperations;
use App\Mcp\Operations\OrganizingOperations;
use App\Mcp\Operations\PlanningOperations;
use App\Mcp\Operations\ReportOperations;
use App\Mcp\Operations\TransactionOperations;

/**
 * Everything an AI client can do. Endpoints are listed here on purpose rather than discovered, so a
 * new endpoint is never exposed by accident. Left out are the ones that hand out access or send data
 * elsewhere (tokens, invitations, member roles, webhooks, alert channels, system settings) and
 * deleting a whole ledger, which cannot be undone.
 */
final class OperationCatalog
{
    /** @var array<string, Operation>|null */
    private ?array $operations = null;

    /**
     * @return array<string, Operation>
     */
    public function all(): array
    {
        return $this->operations ??= array_column([
            ...LedgerOperations::all(),
            ...AccountOperations::all(),
            ...TransactionOperations::all(),
            ...OrganizingOperations::all(),
            ...PlanningOperations::all(),
            ...InvestmentOperations::all(),
            ...AutomationOperations::all(),
            ...ReportOperations::all(),
        ], null, 'name');
    }

    public function find(string $name): ?Operation
    {
        return $this->all()[$name] ?? null;
    }

    /**
     * @return list<string>
     */
    public function names(OperationKind $kind): array
    {
        return array_keys(array_filter($this->all(), fn (Operation $operation) => $operation->kind === $kind));
    }
}
