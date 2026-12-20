<?php

use App\Models\Account;
use App\Models\Ledger;
use Database\Seeders\LinkTypeSeeder;
use Illuminate\Testing\TestResponse;

function feeBalance(Ledger $ledger, Account $account): string
{
    return test()->getJson("/api/v1/ledgers/{$ledger->id}/accounts/{$account->id}")->json('data.balance');
}

function transferWithFee(Account $from, Account $to, array $fee, string $amount = '30000'): TestResponse
{
    $ledger = $from->ledger;

    return test()->postJson("/api/v1/ledgers/{$ledger->id}/transactions", [
        'transactions' => [[
            'type' => 'transfer', 'date' => '2026-03-10', 'description' => 'Card bill', 'amount' => $amount,
            'source_id' => $from->id, 'destination_id' => $to->id,
        ]],
        'fee' => $fee,
    ]);
}

it('charges the fee on top of the amount when it is excluded', function () {
    $ledger = actingAsMember();
    $bank = Account::factory()->for($ledger)->currency('USD')->create();
    $card = Account::factory()->for($ledger)->currency('USD')->create();

    transferWithFee($bank, $card, ['amount' => '60', 'included' => false])
        ->assertCreated()
        ->assertJsonPath('data.transactions.0.amount', '30000.00');

    expect(feeBalance($ledger, $bank))->toBe('-30060.00')
        ->and(feeBalance($ledger, $card))->toBe('30000.00');
});

it('carves the fee out of the amount when it is included', function () {
    $ledger = actingAsMember();
    $bank = Account::factory()->for($ledger)->currency('USD')->create();
    $card = Account::factory()->for($ledger)->currency('USD')->create();

    transferWithFee($bank, $card, ['amount' => '60', 'included' => true])
        ->assertCreated()
        ->assertJsonPath('data.transactions.0.amount', '29940.00');

    expect(feeBalance($ledger, $bank))->toBe('-30000.00')
        ->and(feeBalance($ledger, $card))->toBe('29940.00');
});

it('records the fee as a linked expense with its own payee and category', function () {
    $ledger = actingAsMember();
    $this->seed(LinkTypeSeeder::class);
    $bank = Account::factory()->for($ledger)->currency('USD')->create();
    $card = Account::factory()->for($ledger)->currency('USD')->create();

    $groupId = transferWithFee($bank, $card, ['amount' => '60', 'payee' => 'City Bank', 'category_name' => 'Bank charges'])
        ->assertCreated()->json('data.id');

    $fees = collect(test()->getJson("/api/v1/ledgers/{$ledger->id}/transactions")->json('data'))->flatMap(fn ($group) => $group['transactions'] ?? [$group]);
    $fee = $fees->firstWhere('description', 'Fee: Card bill');

    expect($fee['amount'])->toBe('60.00')
        ->and($fee['destination']['name'])->toBe('City Bank')
        ->and($fee['category']['name'])->toBe('Bank charges');

    test()->getJson("/api/v1/ledgers/{$ledger->id}/transactions/{$groupId}/links")->assertJsonCount(1, 'data');
});

it('rejects a fee that does not fit the amount or transaction', function () {
    $ledger = actingAsMember();
    $bank = Account::factory()->for($ledger)->currency('USD')->create();
    $card = Account::factory()->for($ledger)->currency('USD')->create();

    transferWithFee($bank, $card, ['amount' => '30000', 'included' => true])->assertJsonValidationErrors('fee.amount');

    test()->postJson("/api/v1/ledgers/{$ledger->id}/transactions", [
        'transactions' => [[
            'type' => 'deposit', 'date' => '2026-03-10', 'description' => 'Salary', 'amount' => '100',
            'source_name' => 'Employer', 'destination_id' => $bank->id,
        ]],
        'fee' => ['amount' => '5'],
    ])->assertJsonValidationErrors('fee');
});

it('does not accept a fee when editing', function () {
    $ledger = actingAsMember();
    $bank = Account::factory()->for($ledger)->currency('USD')->create();
    $card = Account::factory()->for($ledger)->currency('USD')->create();

    $id = transferWithFee($bank, $card, ['amount' => '60'])->json('data.id');

    test()->putJson("/api/v1/ledgers/{$ledger->id}/transactions/{$id}", [
        'transactions' => [[
            'type' => 'transfer', 'date' => '2026-03-10', 'description' => 'Card bill', 'amount' => '30000',
            'source_id' => $bank->id, 'destination_id' => $card->id,
        ]],
        'fee' => ['amount' => '60'],
    ])->assertJsonValidationErrors('fee');
});
