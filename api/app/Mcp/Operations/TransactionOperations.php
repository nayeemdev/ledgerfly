<?php

namespace App\Mcp\Operations;

use App\Enums\TransactionType;
use App\Mcp\Field;
use App\Mcp\Operation;
use App\RuleEngine\ActionType;
use Illuminate\JsonSchema\Types\Type;

final class TransactionOperations
{
    /**
     * @return list<Operation>
     */
    public static function all(): array
    {
        return [
            Operation::read('list_transactions', 'ledgers/{ledger_id}/transactions', 'Transactions, newest first, filtered by any combination of fields. Each has its own id, used for bulk changes, and the group_id used by the other transaction operations. A split transaction is several rows with one group_id.', [
                'account_id' => Field::text('Matches either side and adds a running balance for the user\'s own accounts.'),
                'category_id' => Field::text(),
                'tag_id' => Field::text(),
                'budget_id' => Field::text(),
                'bill_id' => Field::text(),
                'type' => Field::listOf(Field::oneOf(TransactionType::class)),
                ...Field::period('First day to include'),
                'search' => Field::text('Text in the description or notes'),
                'min_amount' => Field::amount(),
                'max_amount' => Field::amount(),
                'query' => Field::text('Search language, e.g. coffee category:"Eating out" amount_more:5 -tag:work date_after:2026-01-01 has:attachments'),
                ...Field::pages(),
            ]),
            Operation::read('get_transaction', 'ledgers/{ledger_id}/transactions/{transaction_group_id}', 'One transaction with all its splits.'),
            Operation::save('create_transaction', 'POST', 'ledgers/{ledger_id}/transactions', 'Records a transaction, with one entry in transactions unless it is split.', [
                ...self::fields(),
                'fee' => Field::object([
                    'amount' => Field::amount()->required(),
                    'included' => Field::boolean('True when the transaction amount already includes the fee'),
                    'payee' => Field::text(),
                    'category_name' => Field::text(),
                ], 'Bank fee on a single withdrawal or transfer that has a source_id'),
            ]),
            Operation::save('update_transaction', 'PUT', 'ledgers/{ledger_id}/transactions/{transaction_group_id}', 'Replaces a transaction. Read it first and send every split in full, because anything left out is lost.', self::fields()),
            Operation::save('add_quick_entry', 'POST', 'ledgers/{ledger_id}/quick-entry', 'Records an expense or income from little input. What is missing is taken from the last transaction with the same description, then from the user\'s default account.', [
                'amount' => Field::amount()->required(),
                'description' => Field::text()->required(),
                'type' => Field::oneOf([TransactionType::Withdrawal, TransactionType::Deposit], 'Defaults to withdrawal'),
                'account_id' => Field::text('The user\'s asset account'),
                'counterparty' => Field::text('Name of the payee or payer'),
                'category' => Field::text('Category name, created when new'),
                'date' => Field::date('Defaults to today'),
                'notes' => Field::text(),
            ]),
            Operation::save('bulk_edit_transactions', 'POST', 'ledgers/{ledger_id}/transactions/bulk', 'Applies one change to up to 200 transactions.', [
                'transaction_ids' => self::transactionIds(),
                'action' => Field::oneOf([
                    ActionType::SetCategory, ActionType::ClearCategory, ActionType::SetBudget, ActionType::ClearBudget, ActionType::LinkToBill,
                    ActionType::AddTag, ActionType::RemoveTag, ActionType::RemoveAllTags, ActionType::SetNotes, ActionType::AppendNotes, ActionType::ClearNotes,
                ])->required(),
                'value' => Field::text('Name of the category, budget, bill or tag, or the notes. Needed by every action except the clear and remove_all ones. New categories and tags are created, but budgets and bills must exist.'),
            ]),
            Operation::delete('bulk_delete_transactions', 'ledgers/{ledger_id}/transactions/bulk', 'Deletes up to 200 transactions, including all splits they belong to.', [
                'transaction_ids' => self::transactionIds(),
            ], ['action' => ActionType::DeleteTransaction->value], 'POST'),
            Operation::delete('delete_transaction', 'ledgers/{ledger_id}/transactions/{transaction_group_id}', 'Deletes a transaction with all its splits. restore_transaction brings it back.'),
            Operation::save('restore_transaction', 'POST', 'ledgers/{ledger_id}/transactions/{transaction_group_id}/restore', 'Restores a deleted transaction.'),
            Operation::read('find_similar_transactions', 'ledgers/{ledger_id}/autocomplete/transactions', 'The latest transaction for each matching description, to see how something was booked before.', [
                'search' => Field::text()->required(),
            ]),
            Operation::read('list_frequent_entries', 'ledgers/{ledger_id}/autocomplete/frequent', 'What is recorded most often lately: descriptions, categories and payees.', [
                'type' => Field::oneOf(TransactionType::userManaged()),
            ]),
            Operation::read('list_link_types', 'ledgers/{ledger_id}/link-types', 'The ways two transactions can be linked, e.g. as a refund.'),
            Operation::save('create_link_type', 'POST', 'ledgers/{ledger_id}/link-types', 'Adds a way to link transactions.', [
                'name' => Field::text()->required(),
                'outward' => Field::text('Seen from the first transaction, e.g. refunds')->required(),
                'inward' => Field::text('Seen from the other one, e.g. is refunded by')->required(),
            ]),
            Operation::delete('delete_link_type', 'ledgers/{ledger_id}/link-types/{link_type_id}', 'Deletes a link type added to this ledger.'),
            Operation::read('list_transaction_links', 'ledgers/{ledger_id}/transactions/{transaction_group_id}/links', 'The transactions linked to this one.'),
            Operation::save('link_transactions', 'POST', 'ledgers/{ledger_id}/transactions/{transaction_group_id}/links', 'Links a transaction to another one.', [
                'link_type_id' => Field::text()->required(),
                'group_id' => Field::text('The other transaction')->required(),
                'direction' => Field::oneOf(['outward', 'inward'], 'Defaults to outward'),
                'notes' => Field::text(),
            ]),
            Operation::delete('delete_transaction_link', 'ledgers/{ledger_id}/links/{link_id}', 'Removes the link. Both transactions stay.'),
            Operation::read('list_attachments', 'ledgers/{ledger_id}/attachments', 'Files attached to a transaction or account.', self::attachable()),
            Operation::read('download_attachment', 'ledgers/{ledger_id}/attachments/{attachment_id}/download', 'The contents of an attached file.'),
            Operation::save('add_attachment', 'POST', 'ledgers/{ledger_id}/attachments', 'Attaches a file, such as a receipt, to a transaction or account.', [
                ...self::attachable(),
                'file' => Field::file('An image, PDF, text, CSV or office document')->required(),
                'title' => Field::text(),
            ], file: 'file'),
            Operation::delete('delete_attachment', 'ledgers/{ledger_id}/attachments/{attachment_id}', 'Deletes an attached file.'),
        ];
    }

    /**
     * @return array<string, Type>
     */
    private static function fields(): array
    {
        return [
            'title' => Field::text('Only useful for split transactions'),
            'transactions' => Field::listOf(Field::object([
                'type' => Field::oneOf(TransactionType::userManaged(), 'The same for every split')->required(),
                'date' => Field::date()->required(),
                'description' => Field::text()->required(),
                'amount' => Field::amount('In the currency of the user\'s account')->required(),
                ...self::splitFields(),
            ]))->min(1)->max(100)->required(),
        ];
    }

    /**
     * What a split and a line of a recurring transaction have in common.
     *
     * @return array<string, Type>
     */
    public static function splitFields(): array
    {
        return [
            'source_id' => Field::text('Account the money leaves. An asset account for withdrawals and transfers.'),
            'source_name' => Field::text('Deposits only, instead of source_id: the payer, created when new.'),
            'destination_id' => Field::text('Account the money goes to. An asset account for deposits and transfers.'),
            'destination_name' => Field::text('Withdrawals only, instead of destination_id: the payee, created when new.'),
            'foreign_amount' => Field::amount('In foreign_currency_id, when it was paid in another currency.'),
            'foreign_currency_id' => Field::text(),
            'category_id' => Field::text(),
            'category_name' => Field::text('Instead of category_id. Created when new.'),
            'budget_id' => Field::text(),
            'bill_id' => Field::text(),
            'tags' => Field::listOf(Field::text(), 'Tag names, created when new'),
            'notes' => Field::text(),
        ];
    }

    private static function transactionIds(): Type
    {
        return Field::listOf(Field::text(), 'The id, not group_id, of each transaction')->min(1)->max(200)->required();
    }

    /**
     * @return array<string, Type>
     */
    private static function attachable(): array
    {
        return [
            'attachable_type' => Field::oneOf(['transaction_group', 'account'])->required(),
            'attachable_id' => Field::text('The group_id of a transaction or the id of an account')->required(),
        ];
    }
}
