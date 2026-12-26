<?php

namespace App\Mcp\Tools;

use App\Enums\TokenAbility;
use App\Mcp\OperationCatalog;
use App\Mcp\OperationKind;
use App\Mcp\OperationRunner;
use App\Models\User;
use Illuminate\Container\Attributes\CurrentUser;
use Illuminate\Contracts\JsonSchema\JsonSchema;
use Illuminate\Validation\Rule;
use Laravel\Mcp\Request;
use Laravel\Mcp\Response;
use Laravel\Mcp\Server\Tool;

abstract class RunsOperations extends Tool
{
    public function __construct(private OperationCatalog $catalog, private OperationRunner $runner) {}

    abstract protected function kind(): OperationKind;

    public function name(): string
    {
        return $this->kind()->value;
    }

    public function schema(JsonSchema $schema): array
    {
        return [
            'operation' => $schema->string()->enum($this->catalog->names($this->kind()))->required(),
            'arguments' => $schema->object()->description('The arguments describe_operations lists for this operation.'),
        ];
    }

    public function shouldRegister(#[CurrentUser] User $user): bool
    {
        return $this->kind() === OperationKind::Read || $user->tokenCan(TokenAbility::Mcp->value);
    }

    public function handle(Request $request, #[CurrentUser] User $user): Response
    {
        $validated = $request->validate([
            'operation' => ['required', 'string', Rule::in($this->catalog->names($this->kind()))],
            'arguments' => ['nullable', 'array'],
        ], ['operation.in' => __('This tool has no operation with that name.')]);
        $operation = $this->catalog->all()[$validated['operation']];

        return $this->runner->run($operation, $validated['arguments'] ?? [], $user);
    }
}
