<?php

namespace App\Mcp\Operations;

use App\Enums\TransactionType;
use App\Mcp\Field;
use App\Mcp\Operation;
use Illuminate\JsonSchema\Types\Type;

final class ReportOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('get_summary', 'ledgers/{ledger_id}/summary', 'Net worth, income, spending and top categories for a period, as on the dashboard.', [
                'start' => Field::date()->required(),
                'end' => Field::date()->required(),
            ]),
            Operation::read('get_overview_report', 'ledgers/{ledger_id}/reports/overview', 'Income and expenses over time, account changes, top categories, budgets and net worth for a period.', self::period()),
            Operation::read('get_net_worth_report', 'ledgers/{ledger_id}/reports/net-worth', 'Net worth over time.', self::period()),
            Operation::read('get_category_report', 'ledgers/{ledger_id}/reports/by/category', 'Totals per category over time.', self::breakdown()),
            Operation::read('get_tag_report', 'ledgers/{ledger_id}/reports/by/tag', 'Totals per tag over time.', self::breakdown()),
            Operation::read('get_budget_report', 'ledgers/{ledger_id}/reports/by/budget', 'Totals per budget over time.', self::breakdown()),
            Operation::read('get_counterparty_report', 'ledgers/{ledger_id}/reports/by/counterparty', 'Totals per payee or payer over time.', self::breakdown()),
            Operation::read('estimate_zakat', 'ledgers/{ledger_id}/zakat', 'Estimates zakat on cash, investments and money lent, less debts.', [
                'gold_price' => Field::number('Price of one gram of gold in the primary currency')->required(),
                'date' => Field::date('Defaults to today'),
            ]),
            Operation::read('list_saved_searches', 'ledgers/{ledger_id}/saved-searches', 'The user\'s saved transaction searches.'),
            Operation::save('save_search', 'POST', 'ledgers/{ledger_id}/saved-searches', 'Saves a transaction search under a name.', [
                'name' => Field::text()->required(),
                'query' => Field::text('In the search language of list_transactions')->required(),
            ]),
            Operation::delete('delete_saved_search', 'ledgers/{ledger_id}/saved-searches/{saved_search_id}', 'Deletes a saved search.'),
            Operation::read('export_transactions', 'ledgers/{ledger_id}/export/transactions.csv', 'Transactions as CSV. It can be long, so prefer list_transactions or a report to answer questions.', [
                ...Field::period('First day to include'),
                'query' => Field::text('In the search language of list_transactions'),
            ]),
            Operation::read('export_backup', 'ledgers/{ledger_id}/export/backup.json', 'The whole ledger as JSON. It is very long, so only use it when the user asks for a backup.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function period(): array
    {
        return [
            'start' => Field::date()->required(),
            'end' => Field::date()->required(),
            'interval' => Field::oneOf(['day', 'week', 'month', 'year'], 'Chosen from the length of the period when left out'),
            'accounts' => Field::listOf(Field::text(), 'Only these account ids'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function breakdown(): array
    {
        return [
            ...self::period(),
            'type' => Field::oneOf([TransactionType::Withdrawal, TransactionType::Deposit], 'Defaults to withdrawal, which is spending'),
        ];
    }
}
