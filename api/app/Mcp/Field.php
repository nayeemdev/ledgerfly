<?php

namespace App\Mcp;

use BackedEnum;
use Illuminate\JsonSchema\Types\ArrayType;
use Illuminate\JsonSchema\Types\BooleanType;
use Illuminate\JsonSchema\Types\IntegerType;
use Illuminate\JsonSchema\Types\NumberType;
use Illuminate\JsonSchema\Types\ObjectType;
use Illuminate\JsonSchema\Types\StringType;
use Illuminate\JsonSchema\Types\Type;

/** The kinds of input the API takes, described for AI clients. */
final class Field
{
    public static function text(string $description = ''): StringType
    {
        return self::describe(new StringType, $description);
    }

    public static function amount(string $description = ''): StringType
    {
        return self::describe(new StringType, trim("Positive decimal, e.g. \"12.50\". {$description}"));
    }

    public static function signedAmount(string $description = ''): StringType
    {
        return self::describe(new StringType, trim("Decimal, may be negative, e.g. \"-12.50\". {$description}"));
    }

    public static function date(string $description = ''): StringType
    {
        return self::describe(new StringType, trim("YYYY-MM-DD. {$description}"));
    }

    public static function boolean(string $description = ''): BooleanType
    {
        return self::describe(new BooleanType, $description);
    }

    public static function integer(string $description = ''): IntegerType
    {
        return self::describe(new IntegerType, $description);
    }

    public static function number(string $description = ''): NumberType
    {
        return self::describe(new NumberType, $description);
    }

    /**
     * @param  class-string<BackedEnum>|list<string|BackedEnum>  $values
     */
    public static function oneOf(string|array $values, string $description = ''): StringType
    {
        $values = is_string($values) ? $values::cases() : $values;

        return self::text($description)->enum(array_map(fn (string|BackedEnum $value) => $value instanceof BackedEnum ? $value->value : $value, $values));
    }

    public static function listOf(Type $items, string $description = ''): ArrayType
    {
        return self::describe((new ArrayType)->items($items), $description);
    }

    /**
     * @param  array<string, Type>  $properties
     */
    public static function object(array $properties, string $description = ''): ObjectType
    {
        return self::describe(new ObjectType($properties), $description);
    }

    public static function file(string $description): ObjectType
    {
        return self::object([
            'name' => self::text('File name with its extension, e.g. receipt.pdf')->required(),
            'text' => self::text('Contents of a text file. Send this or base64.'),
            'base64' => self::text('Base64 encoded contents of any file. Send this or text.'),
        ], $description);
    }

    /**
     * @return array<string, Type>
     */
    public static function pages(): array
    {
        return [
            'page' => self::integer('Starts at 1. The response says how many pages there are.'),
            'per_page' => self::integer('Up to '.config()->integer('ledgerfly.pagination.max_per_page').'.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    public static function period(string $default): array
    {
        return [
            'start' => self::date($default),
            'end' => self::date(),
        ];
    }

    /**
     * @template T of Type
     *
     * @param  T  $type
     * @return T
     */
    private static function describe(Type $type, string $description): Type
    {
        return $description === '' ? $type : $type->description($description);
    }
}
