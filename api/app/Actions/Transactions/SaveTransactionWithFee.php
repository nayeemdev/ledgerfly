<?php

namespace App\Actions\Transactions;

use App\Models\Ledger;
use App\Models\LinkType;
use App\Models\TransactionGroup;
use App\Models\User;
use App\Support\Money;
use Illuminate\Support\Facades\DB;

class SaveTransactionWithFee
{
    public function __construct(private SaveTransactionGroup $save) {}

    /**
     * Saves the transaction and records its fee as a separate expense from the same account, linked to it.
     * When the fee is included the entered amount is what left the account, so the fee is carved out of it.
     * Otherwise the fee is charged on top of the amount.
     *
     * @param  array{title?: ?string, transactions: list<array<string, mixed>>}  $data
     * @param  array{amount: string, included?: bool, payee?: ?string, category_name?: ?string}  $fee
     */
    public function handle(Ledger $ledger, ?User $user, array $data, array $fee): TransactionGroup
    {
        return DB::transaction(function () use ($ledger, $user, $data, $fee) {
            $split = $data['transactions'][0];

            if ($fee['included'] ?? false) {
                $data['transactions'][0]['amount'] = Money::of($split['amount'])->sub(Money::of($fee['amount']))->value;
            }

            $group = $this->save->handle($ledger, $user, $data);

            $feeGroup = $this->save->handle($ledger, $user, [
                'transactions' => [[
                    'type' => 'withdrawal',
                    'date' => $split['date'],
                    'description' => __('Fee: :description', ['description' => $split['description']]),
                    'amount' => $fee['amount'],
                    'source_id' => $split['source_id'],
                    'destination_name' => $fee['payee'] ?? __('Bank fee'),
                    'category_name' => $fee['category_name'] ?? __('Fees'),
                ]],
            ]);

            $related = LinkType::availableTo($ledger)->where('name', 'Related')->first();

            if ($related !== null) {
                $ledger->transactionLinks()->create([
                    'link_type_id' => $related->id,
                    'outward_group_id' => $feeGroup->id,
                    'inward_group_id' => $group->id,
                ]);
            }

            return $group;
        });
    }
}
