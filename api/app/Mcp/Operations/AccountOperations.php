<?php

namespace App\Mcp\Operations;

use App\Enums\AccountType;
use App\Enums\AssetRole;
use App\Enums\InterestPeriod;
use App\Enums\LiabilityDirection;
use App\Enums\LiabilityType;
use App\Mcp\Field;
use App\Mcp\Operation;
use Illuminate\JsonSchema\Types\Type;

final class AccountOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_accounts', 'ledgers/{ledger_id}/accounts', 'Accounts with their balances. Asset and liability accounts are the user\'s own, expense accounts are payees and revenue accounts are payers.', [
                'type' => Field::listOf(Field::oneOf(AccountType::userManaged())),
                'active' => Field::boolean(),
            ]),
            Operation::read('get_account', 'ledgers/{ledger_id}/accounts/{account_id}', 'One account with its balance.'),
            Operation::read('get_account_balance_history', 'ledgers/{ledger_id}/accounts/{account_id}/balance-history', 'The balance of an asset or liability account over time.', [
                'start' => Field::date()->required(),
                'end' => Field::date()->required(),
                'interval' => Field::oneOf(['day', 'week', 'month', 'year']),
            ]),
            Operation::save('create_account', 'POST', 'ledgers/{ledger_id}/accounts', 'Creates an account. Payees and payers are also created by name when a transaction uses them.', [
                'type' => Field::oneOf(AccountType::userManaged())->required(),
                ...self::fields(creating: true),
            ]),
            Operation::save('update_account', 'PUT', 'ledgers/{ledger_id}/accounts/{account_id}', 'Changes the given fields of an account. Its type cannot change.', self::fields(creating: false)),
            Operation::save('reconcile_account', 'POST', 'ledgers/{ledger_id}/accounts/{account_id}/reconcile', 'Matches an account to a bank statement by booking the difference as a reconciliation transaction.', [
                'date' => Field::date('Statement date')->required(),
                'balance' => Field::signedAmount('Balance on the statement')->required(),
            ]),
            Operation::delete('delete_account', 'ledgers/{ledger_id}/accounts/{account_id}', 'Deletes an account and every transaction on it, also from the other account involved. To keep the history, set active to false with update_account instead.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function fields(bool $creating): array
    {
        return [
            'name' => Field::text()->required($creating),
            'currency_id' => Field::text('From list_currencies. Required for a new asset or liability account.'),
            'asset_role' => Field::oneOf(AssetRole::class, 'Asset accounts only, and required for a new one.'),
            'liability_type' => Field::oneOf(LiabilityType::class, 'Liability accounts only, and required for a new one.'),
            'liability_direction' => Field::oneOf(LiabilityDirection::class, 'Liability accounts only, and required for a new one. owed: the user owes it, lent: it is owed to the user.'),
            'interest' => Field::number('Liability accounts only. Percentage from 0 to 100.')->nullable(),
            'interest_period' => Field::oneOf(InterestPeriod::class, 'Liability accounts only.'),
            'opening_balance' => Field::signedAmount('Asset and liability accounts only.')->nullable(),
            'opening_balance_date' => Field::date('Required with opening_balance.')->nullable(),
            'credit_card_payment_day' => Field::integer('Day of the month, 1 to 31')->nullable(),
            'iban' => Field::text()->nullable(),
            'bic' => Field::text()->nullable(),
            'account_number' => Field::text()->nullable(),
            'virtual_balance' => Field::signedAmount('Asset and liability accounts only.')->nullable(),
            'low_balance_threshold' => Field::signedAmount('Alerts the members when the balance drops below it. Asset and liability accounts only.')->nullable(),
            'active' => Field::boolean(),
            'include_net_worth' => Field::boolean(),
            'order' => Field::integer(),
            'notes' => Field::text()->nullable(),
            'object_group' => Field::text('Name of the group to show it in, created when new.')->nullable(),
        ];
    }
}
