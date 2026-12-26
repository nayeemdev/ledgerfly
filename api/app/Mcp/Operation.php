<?php

namespace App\Mcp;

use Illuminate\JsonSchema\Types\ObjectType;
use Illuminate\JsonSchema\Types\Type;
use Illuminate\Validation\ValidationException;

/**
 * One API endpoint an AI client can use. The fields describe the input to the client; the
 * endpoint itself still validates and authorizes every call.
 */
final readonly class Operation
{
    /**
     * @param  string  $uri  Path below the API prefix. Its {placeholders} become required arguments.
     * @param  array<string, Type>  $fields  Query or body fields
     * @param  array<string, mixed>  $fixed  Values always sent, which the client cannot change
     * @param  ?string  $file  The field sent as an uploaded file
     */
    private function __construct(
        public string $name,
        public OperationKind $kind,
        public string $method,
        public string $uri,
        public string $description,
        private array $fields,
        private array $fixed = [],
        public ?string $file = null,
    ) {}

    /**
     * @param  array<string, Type>  $fields
     */
    public static function read(string $name, string $uri, string $description, array $fields = [], string $method = 'GET'): self
    {
        return new self($name, OperationKind::Read, $method, $uri, $description, $fields);
    }

    /**
     * @param  array<string, Type>  $fields
     */
    public static function save(string $name, string $method, string $uri, string $description, array $fields = [], ?string $file = null): self
    {
        return new self($name, OperationKind::Save, $method, $uri, $description, $fields, file: $file);
    }

    /**
     * @param  array<string, Type>  $fields
     * @param  array<string, mixed>  $fixed
     */
    public static function delete(string $name, string $uri, string $description, array $fields = [], array $fixed = [], string $method = 'DELETE'): self
    {
        return new self($name, OperationKind::Delete, $method, $uri, $description, $fields, $fixed);
    }

    /**
     * @return array<string, mixed>
     */
    public function inputSchema(): array
    {
        $path = array_fill_keys($this->pathArguments(), null);

        foreach ($path as $name => $_) {
            $path[$name] = Field::text()->required();
        }

        $schema = (new ObjectType([...$path, ...$this->fields]))->withoutAdditionalProperties()->toArray();
        $schema['properties'] ??= (object) [];

        return $schema;
    }

    /**
     * Splits the arguments into the path to call and the fields to send with it. Unknown arguments
     * are refused, because a misspelled filter would otherwise quietly return the wrong figures.
     *
     * @param  array<string, mixed>  $arguments
     * @return array{path: string, input: array<string, mixed>}
     *
     * @throws ValidationException
     */
    public function resolve(array $arguments): array
    {
        $properties = (array) $this->inputSchema()['properties'];
        $errors = [];

        foreach ($arguments as $name => $value) {
            if (! isset($properties[$name])) {
                $errors[$name] = __('Unknown argument. :operation accepts: :names.', ['operation' => $this->name, 'names' => implode(', ', array_keys($properties)) ?: '-']);
            } elseif ($value !== null && isset($properties[$name]['enum']) && ! in_array($value, $properties[$name]['enum'], true)) {
                $errors[$name] = __('Must be one of: :values.', ['values' => implode(', ', $properties[$name]['enum'])]);
            }
        }

        $path = $this->uri;

        foreach ($this->pathArguments() as $name) {
            $value = $arguments[$name] ?? null;

            if (! is_string($value) || preg_match('/^[A-Za-z0-9_-]+$/', $value) !== 1) {
                $errors[$name] ??= __('This is required and must be an id returned by another operation or one of the listed values.');

                continue;
            }

            $path = str_replace('{'.$name.'}', $value, $path);
        }

        if ($errors !== []) {
            throw ValidationException::withMessages($errors);
        }

        return ['path' => $path, 'input' => [...array_diff_key($arguments, array_flip($this->pathArguments())), ...$this->fixed]];
    }

    /**
     * @return list<string>
     */
    private function pathArguments(): array
    {
        preg_match_all('/\{(\w+)\}/', $this->uri, $matches);

        return $matches[1];
    }
}
