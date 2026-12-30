<?php

namespace App\Mcp\Operations;

use App\Enums\AutoBudgetType;
use App\Enums\RepeatFrequency;
use App\Enums\RepetitionType;
use App\Enums\TransactionType;
use App\Enums\WeekendHandling;
use App\Mcp\Field;
use App\Mcp\Operation;
use Illuminate\JsonSchema\Types\Type;

final class PlanningOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_budgets', 'ledgers/{ledger_id}/budgets', 'Budgets with what was spent and their limits in a period.', ['active' => Field::boolean(), ...Field::period('Defaults to this month')]),
            Operation::read('get_budget', 'ledgers/{ledger_id}/budgets/{budget_id}', 'One budget with what was spent and its limits in a period.', Field::period('Defaults to this month')),
            Operation::save('create_budget', 'POST', 'ledgers/{ledger_id}/budgets', 'Creates a budget. Give it an amount with the auto_budget fields, which set a limit every period, or with set_budget_limit.', self::budget(creating: true)),
            Operation::save('update_budget', 'PUT', 'ledgers/{ledger_id}/budgets/{budget_id}', 'Changes the given fields of a budget.', self::budget(creating: false)),
            Operation::delete('delete_budget', 'ledgers/{ledger_id}/budgets/{budget_id}', 'Deletes a budget and its limits. Its transactions stay.'),
            Operation::save('set_budget_limit', 'POST', 'ledgers/{ledger_id}/budgets/{budget_id}/limits', 'Sets how much can be spent in a period, replacing the limit for exactly those dates and currency.', self::limit()),
            Operation::save('update_budget_limit', 'PATCH', 'ledgers/{ledger_id}/budgets/{budget_id}/limits/{limit_id}', 'Changes the amount of a limit.', ['amount' => Field::amount()->required()]),
            Operation::delete('delete_budget_limit', 'ledgers/{ledger_id}/budgets/{budget_id}/limits/{limit_id}', 'Deletes a limit.'),
            Operation::read('list_available_budgets', 'ledgers/{ledger_id}/available-budgets', 'The total set aside for budgeting in a period.', [
                'start' => Field::date()->required(),
                'end' => Field::date()->required(),
            ]),
            Operation::save('set_available_budget', 'POST', 'ledgers/{ledger_id}/available-budgets', 'Sets the total available for budgeting in a period.', self::limit()),
            Operation::delete('delete_available_budget', 'ledgers/{ledger_id}/available-budgets/{available_budget_id}', 'Deletes the total set for a period.'),
            Operation::read('list_bills', 'ledgers/{ledger_id}/bills', 'Bills and subscriptions with their expected dates and payments in a period.', ['active' => Field::boolean(), ...Field::period('Defaults to this month')]),
            Operation::read('get_bill', 'ledgers/{ledger_id}/bills/{bill_id}', 'One bill with its expected dates and payments in a period.', Field::period('Defaults to this month')),
            Operation::save('create_bill', 'POST', 'ledgers/{ledger_id}/bills', 'Creates a bill or subscription to be reminded of. It is paid by a transaction with its bill_id.', self::bill(creating: true)),
            Operation::save('update_bill', 'PUT', 'ledgers/{ledger_id}/bills/{bill_id}', 'Changes the given fields of a bill.', self::bill(creating: false)),
            Operation::delete('delete_bill', 'ledgers/{ledger_id}/bills/{bill_id}', 'Deletes a bill. Its payments stay.'),
            Operation::read('list_piggy_banks', 'ledgers/{ledger_id}/piggy-banks', 'Savings goals with what is saved.', ['active' => Field::boolean()]),
            Operation::read('get_piggy_bank', 'ledgers/{ledger_id}/piggy-banks/{piggy_bank_id}', 'One savings goal with its history.'),
            Operation::save('create_piggy_bank', 'POST', 'ledgers/{ledger_id}/piggy-banks', 'Creates a savings goal.', self::piggyBank(creating: true)),
            Operation::save('update_piggy_bank', 'PUT', 'ledgers/{ledger_id}/piggy-banks/{piggy_bank_id}', 'Changes the given fields of a savings goal.', self::piggyBank(creating: false)),
            Operation::save('move_piggy_bank_money', 'POST', 'ledgers/{ledger_id}/piggy-banks/{piggy_bank_id}/move', 'Sets money in one of its accounts aside for a savings goal, or releases it. No transaction is recorded.', [
                'account_id' => Field::text('One of the accounts linked to the goal')->required(),
                'amount' => Field::signedAmount('Positive adds, negative takes out.')->required(),
                'date' => Field::date('Defaults to today'),
            ]),
            Operation::delete('delete_piggy_bank', 'ledgers/{ledger_id}/piggy-banks/{piggy_bank_id}', 'Deletes a savings goal. The money stays in its accounts.'),
            Operation::read('list_recurring_transactions', 'ledgers/{ledger_id}/recurrences', 'Recurring transactions with their next dates.'),
            Operation::read('get_recurring_transaction', 'ledgers/{ledger_id}/recurrences/{recurrence_id}', 'One recurring transaction.'),
            Operation::save('create_recurring_transaction', 'POST', 'ledgers/{ledger_id}/recurrences', 'Records a transaction automatically on a schedule.', self::recurrence(creating: true)),
            Operation::save('update_recurring_transaction', 'PUT', 'ledgers/{ledger_id}/recurrences/{recurrence_id}', 'Changes the given fields. repetition and transactions are each replaced as a whole.', self::recurrence(creating: false)),
            Operation::save('trigger_recurring_transaction', 'POST', 'ledgers/{ledger_id}/recurrences/{recurrence_id}/trigger', 'Records the transaction now for a date.', ['date' => Field::date('Defaults to today')]),
            Operation::delete('delete_recurring_transaction', 'ledgers/{ledger_id}/recurrences/{recurrence_id}', 'Stops and deletes a recurring transaction. What it recorded stays.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function budget(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'active' => Field::boolean(),
            'order' => Field::integer(),
            'notes' => Field::text()->nullable(),
            'auto_budget_type' => Field::oneOf(AutoBudgetType::class, 'How each new limit is set: the same amount (reset), plus what was left (rollover), or corrected for overspending (adjusted). Needs the three fields below.')->nullable(),
            'auto_budget_currency_id' => Field::text()->nullable(),
            'auto_budget_amount' => Field::amount()->nullable(),
            'auto_budget_period' => Field::oneOf(RepeatFrequency::class)->nullable(),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function limit(): array
    {
        return [
            'currency_id' => Field::text()->required(),
            'start_date' => Field::date()->required(),
            'end_date' => Field::date()->required(),
            'amount' => Field::amount()->required(),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function bill(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'currency_id' => Field::text()->required($creating),
            'amount_min' => Field::amount('Lowest amount expected')->required($creating),
            'amount_max' => Field::amount('Highest amount expected. The same as amount_min when it is fixed.')->required($creating),
            'date' => Field::date('First due date')->required($creating),
            'repeat_freq' => Field::oneOf(RepeatFrequency::class)->required($creating),
            'skip' => Field::integer('Periods to skip in between, e.g. 1 with monthly is every other month'),
            'end_date' => Field::date()->nullable(),
            'extension_date' => Field::date('When the contract is extended')->nullable(),
            'active' => Field::boolean(),
            'order' => Field::integer(),
            'notes' => Field::text()->nullable(),
            'object_group' => Field::text('Name of the group to show it in, created when new.')->nullable(),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function piggyBank(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'currency_id' => Field::text()->required($creating),
            'account_ids' => Field::listOf(Field::text(), 'Asset accounts the money is saved in')->min(1)->required($creating),
            'target_amount' => Field::amount()->nullable(),
            'start_date' => Field::date()->nullable(),
            'target_date' => Field::date()->nullable(),
            'active' => Field::boolean(),
            'order' => Field::integer(),
            'notes' => Field::text()->nullable(),
            'object_group' => Field::text('Name of the group to show it in, created when new.')->nullable(),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function recurrence(bool $creating): array
    {
        return [
            'type' => Field::oneOf(TransactionType::userManaged())->required($creating),
            'title' => Field::text()->required($creating),
            'description' => Field::text()->nullable(),
            'first_date' => Field::date()->required($creating),
            'repeat_until' => Field::date()->nullable(),
            'max_occurrences' => Field::integer()->nullable(),
            'apply_rules' => Field::boolean(),
            'active' => Field::boolean(),
            'repetition' => Field::object([
                'type' => Field::oneOf(RepetitionType::class, 'ndom is a weekday of the month, such as the second Tuesday.')->required(),
                'moment' => Field::text('weekly: weekday 1 (Monday) to 7. monthly: day 1 to 31. ndom: week,weekday, e.g. 2,2. yearly: MM-DD. daily: leave out.'),
                'skip' => Field::integer('Periods to skip in between'),
                'weekend' => Field::oneOf(WeekendHandling::class, 'When it falls on a weekend: keep the date, skip it, or move it to the working day before or after.'),
            ])->required($creating),
            'transactions' => Field::listOf(Field::object([
                'description' => Field::text()->required(),
                'amount' => Field::amount()->required(),
                ...TransactionOperations::splitFields(),
            ]))->min(1)->max(20)->required($creating),
        ];
    }
}
