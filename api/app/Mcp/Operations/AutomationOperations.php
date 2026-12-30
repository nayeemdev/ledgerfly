<?php

namespace App\Mcp\Operations;

use App\Import\CsvReader;
use App\Mcp\Field;
use App\Mcp\Operation;
use App\RuleEngine\ActionType;
use App\RuleEngine\TriggerType;
use Illuminate\JsonSchema\Types\Type;

final class AutomationOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_rules', 'ledgers/{ledger_id}/rule-groups', 'Rule groups with their rules, in the order they run.'),
            Operation::read('get_rule', 'ledgers/{ledger_id}/rules/{rule_id}', 'One rule.'),
            Operation::read('list_rule_options', 'rule-options', 'The triggers and actions a rule can have, and which need a value.'),
            Operation::save('create_rule_group', 'POST', 'ledgers/{ledger_id}/rule-groups', 'Creates a rule group.', self::ruleGroup(creating: true)),
            Operation::save('update_rule_group', 'PATCH', 'ledgers/{ledger_id}/rule-groups/{rule_group_id}', 'Changes the given fields of a rule group.', self::ruleGroup(creating: false)),
            Operation::delete('delete_rule_group', 'ledgers/{ledger_id}/rule-groups/{rule_group_id}', 'Deletes a rule group and the rules in it.'),
            Operation::save('create_rule', 'POST', 'ledgers/{ledger_id}/rules', 'Creates a rule that changes matching transactions when they are saved. Try it with test_rule before apply_rule.', self::rule(creating: true)),
            Operation::save('update_rule', 'PUT', 'ledgers/{ledger_id}/rules/{rule_id}', 'Changes the given fields of a rule. triggers and actions are each replaced as a whole.', self::rule(creating: false)),
            Operation::delete('delete_rule', 'ledgers/{ledger_id}/rules/{rule_id}', 'Deletes a rule. Transactions it changed stay as they are.'),
            Operation::read('test_rule', 'ledgers/{ledger_id}/rules/{rule_id}/test', 'Existing transactions the rule would match, without changing them.', Field::period('First day to include'), 'POST'),
            Operation::save('apply_rule', 'POST', 'ledgers/{ledger_id}/rules/{rule_id}/apply', 'Runs the rule on all matching existing transactions, which cannot be undone. Use test_rule first.', Field::period('First day to include')),
            Operation::read('list_imports', 'ledgers/{ledger_id}/imports', 'Recent imports and saved import profiles.'),
            Operation::read('get_import', 'ledgers/{ledger_id}/imports/{import_id}', 'One import with its progress. Imports run in the background.'),
            Operation::read('get_import_template', 'ledgers/{ledger_id}/imports/template.csv', 'An empty CSV with the columns that are recognised automatically.'),
            Operation::save('upload_import', 'POST', 'ledgers/{ledger_id}/imports', 'Uploads a bank statement. Nothing is booked yet: check it with preview_import, then use run_import. The response has sample rows and suggested columns.', [
                'file' => Field::file('A CSV file, or a camt.053 file with the extension .xml')->required(),
            ], 'file'),
            Operation::read('preview_import', 'ledgers/{ledger_id}/imports/{import_id}/preview', 'What an import would book, with errors and duplicates.', self::import(), 'POST'),
            Operation::save('run_import', 'POST', 'ledgers/{ledger_id}/imports/{import_id}/run', 'Books the rows of an uploaded statement in the background.', [
                ...self::import(),
                'save_profile_as' => Field::text('Saves these settings under a name for next time'),
            ]),
            Operation::delete('delete_import', 'ledgers/{ledger_id}/imports/{import_id}', 'Deletes the uploaded file and import. Transactions it booked stay.'),
            Operation::delete('delete_import_profile', 'ledgers/{ledger_id}/import-profiles/{profile_id}', 'Deletes a saved import profile.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function ruleGroup(bool $creating): array
    {
        return [
            'title' => Field::text()->required($creating),
            'description' => Field::text()->nullable(),
            'order' => Field::integer(),
            'active' => Field::boolean(),
            'stop_processing' => Field::boolean('Stop running rules after one in this group matched'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function rule(bool $creating): array
    {
        return [
            'rule_group_id' => Field::text()->required($creating),
            'title' => Field::text()->required($creating),
            'description' => Field::text()->nullable(),
            'trigger_on' => Field::oneOf(['store', 'update', 'both'], 'Run when a transaction is added, changed or both'),
            'strict' => Field::boolean('True when all triggers must match, false when one is enough'),
            'stop_processing' => Field::boolean('Skip the rest of its group after this rule matched'),
            'active' => Field::boolean(),
            'order' => Field::integer(),
            'triggers' => Field::listOf(Field::object([
                'type' => Field::oneOf(TriggerType::class)->required(),
                'value' => Field::text('Text, name, amount, currency code or date to compare with. Names, not ids.'),
                'negated' => Field::boolean('Match when the trigger does not'),
            ]))->min(1)->max(30)->required($creating),
            'actions' => Field::listOf(Field::object([
                'type' => Field::oneOf(ActionType::class)->required(),
                'value' => Field::text('The text, or the name of the category, budget, bill, tag or account. Names, not ids.'),
            ]))->min(1)->max(30)->required($creating),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function import(): array
    {
        return [
            'account_id' => Field::text('Asset or liability account the statement is from')->required(),
            'columns' => Field::object(
                array_fill_keys(CsvReader::FIELDS, Field::integer()),
                'Column number of each field, starting at 0. Required for CSV, with at least date and amount, or date with debit and credit.',
            ),
            'has_header' => Field::boolean(),
            'date_format' => Field::oneOf(CsvReader::DATE_FORMATS),
            'decimal_separator' => Field::oneOf(['.', ',']),
            'delimiter' => Field::oneOf([',', ';', "\t", '|']),
            'negate' => Field::boolean('Swap money in and out'),
            'skip_duplicates' => Field::boolean(),
            'apply_rules' => Field::boolean(),
        ];
    }
}
