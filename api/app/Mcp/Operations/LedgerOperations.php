<?php

namespace App\Mcp\Operations;

use App\Mcp\Field;
use App\Mcp\Operation;

final class LedgerOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_ledgers', 'ledgers', 'The ledgers the user is a member of, with their role, primary currency and default accounts.'),
            Operation::read('get_ledger', 'ledgers/{ledger_id}', 'One ledger.'),
            Operation::save('create_ledger', 'POST', 'ledgers', 'Creates a ledger owned by the user, with a starter set of categories.', [
                'name' => Field::text()->required(),
                'primary_currency_id' => Field::text('From list_currencies. Reports are converted to this currency.')->required(),
                'fiscal_year_start' => Field::text('MM-DD'),
            ]),
            Operation::save('update_ledger', 'PATCH', 'ledgers/{ledger_id}', 'Changes the given fields of a ledger. Owners only.', [
                'name' => Field::text(),
                'primary_currency_id' => Field::text(),
                'fiscal_year_start' => Field::text('MM-DD'),
            ]),
            Operation::save('set_default_accounts', 'PATCH', 'ledgers/{ledger_id}/membership', 'Sets which asset accounts the user\'s quick entries use in this ledger.', [
                'default_account_id' => Field::text('For expenses')->nullable(),
                'default_income_account_id' => Field::text('For income')->nullable(),
            ]),
            Operation::read('list_members', 'ledgers/{ledger_id}/members', 'The people who share the ledger and their roles.'),
            Operation::read('get_user', 'user', 'The signed in user and their preferences.'),
            Operation::save('update_preferences', 'PATCH', 'user/preferences', 'Changes the given preferences of the user.', [
                'locale' => Field::text(),
                'timezone' => Field::text('IANA name, e.g. Asia/Dhaka'),
                'theme' => Field::oneOf(['system', 'light', 'dark']),
                'first_day_of_week' => Field::integer('0 is Sunday, 6 is Saturday'),
                'view_range' => Field::oneOf(['week', 'month', 'quarter', 'year']),
                'dashboard_hidden' => Field::listOf(Field::oneOf(array_values(config()->array('ledgerfly.dashboard_widgets'))), 'Dashboard widgets to hide. Replaces the current list.'),
            ]),
            Operation::read('list_currencies', 'currencies', 'All currencies with the ids other operations need.'),
            Operation::read('list_exchange_rates', 'ledgers/{ledger_id}/exchange-rates', 'The latest exchange rates, by default from the primary currency.', [
                'from_currency_id' => Field::text(),
                'to_currency_id' => Field::text(),
            ]),
            Operation::save('set_exchange_rate', 'POST', 'ledgers/{ledger_id}/exchange-rates', 'Adds or replaces the ledger\'s own rate for a date.', [
                'from_currency_id' => Field::text()->required(),
                'to_currency_id' => Field::text()->required(),
                'date' => Field::date()->required(),
                'rate' => Field::amount('How much of the second currency one unit of the first buys.')->required(),
            ]),
            Operation::save('fetch_exchange_rates', 'POST', 'ledgers/{ledger_id}/exchange-rates/fetch', 'Fetches today\'s rates from the configured provider.'),
            Operation::delete('delete_exchange_rate', 'ledgers/{ledger_id}/exchange-rates/{exchange_rate_id}', 'Deletes a rate added to this ledger.'),
            Operation::read('list_notifications', 'notifications', 'The user\'s notifications, newest first.', [
                'unread' => Field::boolean('Only unread ones'),
                ...Field::pages(),
            ]),
            Operation::save('mark_notification_read', 'POST', 'notifications/{notification_id}/read', 'Marks one notification as read.'),
            Operation::save('mark_all_notifications_read', 'POST', 'notifications/read-all', 'Marks all notifications as read.'),
            Operation::delete('delete_notification', 'notifications/{notification_id}', 'Deletes a notification.'),
        ];
    }
}
