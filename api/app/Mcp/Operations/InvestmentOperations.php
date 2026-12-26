<?php

namespace App\Mcp\Operations;

use App\Enums\InvestmentEventType;
use App\Enums\InvestmentKind;
use App\Enums\RepeatFrequency;
use App\Mcp\Field;
use App\Mcp\Operation;
use Illuminate\JsonSchema\Types\Type;

final class InvestmentOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_investments', 'ledgers/{ledger_id}/investments', 'Investments with their value, gain and income, and a portfolio summary.', ['status' => Field::oneOf(['open', 'closed'])]),
            Operation::read('get_investment', 'ledgers/{ledger_id}/investments/{investment_id}', 'One investment with its events and expected payouts.'),
            Operation::save('create_investment', 'POST', 'ledgers/{ledger_id}/investments', 'Adds an investment, optionally with its first purchase.', [
                ...self::fields(creating: true),
                'currency_id' => Field::text()->required(),
                'purchase' => Field::object([
                    'amount' => Field::amount('Total paid')->required(),
                    'units' => Field::amount('Required for stock, etf, mutual_fund and gold.'),
                    'date' => Field::date()->required(),
                    'account_id' => Field::text('Asset account it was paid from. Without it no money moves and it counts as already owned.'),
                ]),
            ]),
            Operation::save('update_investment', 'PUT', 'ledgers/{ledger_id}/investments/{investment_id}', 'Changes the given fields of an investment. Its currency cannot change.', self::fields(creating: false)),
            Operation::delete('delete_investment', 'ledgers/{ledger_id}/investments/{investment_id}', 'Deletes an investment with its account and every transaction booked on it.'),
            Operation::save('record_investment_event', 'POST', 'ledgers/{ledger_id}/investments/{investment_id}/events', 'Records a purchase, sale, payout or new value, and books the money that moves.', [
                'type' => Field::oneOf(InvestmentEventType::class)->required(),
                'date' => Field::date()->required(),
                'amount' => Field::amount('Total. Required, except for the valuation of an investment held in units.'),
                'units' => Field::amount('Required to buy or sell stock, etf, mutual_fund and gold.'),
                'price' => Field::amount('Price per unit. Required for the valuation of an investment held in units.'),
                'account_id' => Field::text('Asset account the money moves from or to. Required to sell, for income unless reinvest is true, and to buy more of what is already held.'),
                'close' => Field::boolean('A sale that ends an investment not held in units'),
                'reinvest' => Field::boolean('Income that stays in the investment'),
                'user_id' => Field::text('Ledger member who made the purchase. Defaults to the user.'),
            ]),
            Operation::delete('delete_investment_event', 'ledgers/{ledger_id}/investments/{investment_id}/events/{event_id}', 'Deletes an event and the transaction booked with it.'),
            Operation::save('renew_investment', 'POST', 'ledgers/{ledger_id}/investments/{investment_id}/renew', 'Rolls a matured deposit into a new term. Not for investments held in units.', [
                'date' => Field::date('First day of the new term')->required(),
                'amount' => Field::amount('Amount renewed including interest. Defaults to the current value.'),
                'maturity_date' => Field::date(),
                'interest_rate' => Field::number('Yearly percentage'),
            ]),
            Operation::read('get_investment_income', 'ledgers/{ledger_id}/investments/income', 'Income and realised gains per investment in a period.', Field::period('Defaults to this year')),
            Operation::read('get_investment_calendar', 'ledgers/{ledger_id}/investments/calendar', 'Coming payouts, installments and maturities, and overdue payouts.', [
                'months' => Field::integer('How far to look ahead, 1 to 36'),
            ]),
            Operation::read('project_investment', 'ledgers/{ledger_id}/investments/projection', 'Calculates what an offer would return, without saving anything. Needs a maturity_date, a payout_frequency or both.', [
                'amount' => Field::amount()->required(),
                'interest_rate' => Field::number('Yearly percentage')->required(),
                'start_date' => Field::date()->required(),
                'maturity_date' => Field::date(),
                'payout_frequency' => Field::oneOf(RepeatFrequency::class),
                'tax_rate' => Field::number('Percentage withheld from payouts'),
                'contribution_amount' => Field::amount('Paid in every period'),
                'contribution_frequency' => Field::oneOf(RepeatFrequency::class, 'Required with contribution_amount.'),
            ], 'POST'),
            Operation::read('get_investment_targets', 'ledgers/{ledger_id}/investment-targets', 'The target share of each kind of investment.'),
            Operation::save('set_investment_targets', 'PUT', 'ledgers/{ledger_id}/investment-targets', 'Replaces the target mix. Kinds left out have no target.', [
                'targets' => Field::listOf(Field::object([
                    'kind' => Field::oneOf(InvestmentKind::class)->required(),
                    'percent' => Field::number()->required(),
                ]))->required(),
            ]),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function fields(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'kind' => Field::oneOf(InvestmentKind::class, 'stock, etf, mutual_fund and gold are held in units.')->required($creating),
            'symbol' => Field::text()->nullable(),
            'interest_rate' => Field::number('Yearly percentage')->nullable(),
            'payout_frequency' => Field::oneOf(RepeatFrequency::class, 'Needs start_date.')->nullable(),
            'start_date' => Field::date()->nullable(),
            'maturity_date' => Field::date()->nullable(),
            'tax_rate' => Field::number('Percentage withheld from payouts')->nullable(),
            'notes' => Field::text()->nullable(),
            'contribution_amount' => Field::amount('Installment booked automatically every period. Needs the three fields below.')->nullable(),
            'contribution_frequency' => Field::oneOf(RepeatFrequency::class)->nullable(),
            'contribution_account_id' => Field::text('Asset account installments are paid from')->nullable(),
            'next_contribution_date' => Field::date()->nullable(),
        ];
    }
}
