<?php

namespace App\Mcp\Tools;

use App\Mcp\OperationCatalog;
use Illuminate\Contracts\JsonSchema\JsonSchema;
use Laravel\Mcp\Request;
use Laravel\Mcp\Response;
use Laravel\Mcp\Server\Tool;
use Laravel\Mcp\Server\Tools\Annotations\IsReadOnly;

#[IsReadOnly]
class DescribeOperations extends Tool
{
    protected string $name = 'describe_operations';

    protected string $description = 'Explains what operations do and returns the JSON schema of their arguments. Call it before using an operation for the first time.';

    public function __construct(private OperationCatalog $catalog) {}

    public function schema(JsonSchema $schema): array
    {
        return [
            'operations' => $schema->array()
                ->items($schema->string())
                ->min(1)
                ->max(20)
                ->description('Operation names as listed by read_data, save_data and delete_data.')
                ->required(),
        ];
    }

    public function handle(Request $request): Response
    {
        /** @var list<string> $names */
        $names = $request->validate([
            'operations' => ['required', 'array', 'min:1', 'max:20'],
            'operations.*' => ['required', 'string'],
        ])['operations'];
        $described = [];

        foreach ($names as $name) {
            $operation = $this->catalog->find($name);
            $described[$name] = $operation === null ? ['error' => 'There is no operation with this name.'] : [
                'tool' => $operation->kind->value,
                'description' => $operation->description,
                'arguments' => $operation->inputSchema(),
            ];
        }

        return Response::text(json_encode($described, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE));
    }
}
