<?php

namespace App\Mcp\Operations;

use App\Mcp\Field;
use App\Mcp\Operation;
use Illuminate\JsonSchema\Types\Type;

final class OrganizingOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_categories', 'ledgers/{ledger_id}/categories', 'Categories with how many transactions each has.', ['search' => Field::text(), ...Field::pages()]),
            Operation::read('get_category', 'ledgers/{ledger_id}/categories/{category_id}', 'One category.'),
            Operation::read('list_category_styles', 'category-styles', 'The icons and colors a category can have.'),
            Operation::save('create_category', 'POST', 'ledgers/{ledger_id}/categories', 'Creates a category.', self::category(creating: true)),
            Operation::save('update_category', 'PUT', 'ledgers/{ledger_id}/categories/{category_id}', 'Changes the given fields of a category.', self::category(creating: false)),
            Operation::delete('delete_category', 'ledgers/{ledger_id}/categories/{category_id}', 'Deletes a category. Its transactions stay, without a category.'),
            Operation::read('list_tags', 'ledgers/{ledger_id}/tags', 'Tags with how many transactions each has.', ['search' => Field::text(), ...Field::pages()]),
            Operation::read('get_tag', 'ledgers/{ledger_id}/tags/{tag_id}', 'One tag.'),
            Operation::save('create_tag', 'POST', 'ledgers/{ledger_id}/tags', 'Creates a tag.', self::tag(creating: true)),
            Operation::save('update_tag', 'PUT', 'ledgers/{ledger_id}/tags/{tag_id}', 'Changes the given fields of a tag.', self::tag(creating: false)),
            Operation::delete('delete_tag', 'ledgers/{ledger_id}/tags/{tag_id}', 'Deletes a tag. Its transactions stay.'),
            Operation::read('list_groups', 'ledgers/{ledger_id}/object-groups', 'The groups that accounts, bills and piggy banks are shown in.'),
            Operation::save('update_group', 'PATCH', 'ledgers/{ledger_id}/object-groups/{group_id}', 'Renames or reorders a group.', [
                'title' => Field::text(),
                'order' => Field::integer(),
            ]),
            Operation::delete('delete_group', 'ledgers/{ledger_id}/object-groups/{group_id}', 'Deletes a group. What was in it stays.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function category(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'icon' => Field::text('From list_category_styles. Chosen from the name when left out of a new category.'),
            'color' => Field::text('From list_category_styles'),
            'notes' => Field::text()->nullable(),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function tag(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'description' => Field::text()->nullable(),
            'date' => Field::date()->nullable(),
        ];
    }
}
