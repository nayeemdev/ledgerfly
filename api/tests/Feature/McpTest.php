<?php

use App\Enums\LedgerRole;
use App\Mcp\OperationCatalog;
use App\Mcp\OperationKind;
use App\Models\Account;
use App\Models\Currency;
use App\Models\Ledger;
use App\Models\User;
use App\Support\SystemSettings;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Facades\Storage;
use Illuminate\Testing\TestResponse;

beforeEach(function () {
    SystemSettings::save(['mcp_enabled' => true]);
    $this->user = User::factory()->create();
    $this->ledger = Ledger::factory()->create();
    $this->ledger->addMember($this->user, LedgerRole::Owner);
});

function mcp(User $user, string $method, array $params = [], string $ability = 'mcp'): TestResponse
{
    app('auth')->forgetGuards();

    return test()->withToken($user->createToken('AI', [$ability])->plainTextToken)
        ->postJson('/api/v1/mcp', ['jsonrpc' => '2.0', 'id' => 1, 'method' => $method, 'params' => (object) $params]);
}

/** Runs an operation and returns [failed, decoded text]. */
function runOperation(User $user, string $tool, string $operation, array $arguments = [], string $ability = 'mcp'): array
{
    $result = mcp($user, 'tools/call', ['name' => $tool, 'arguments' => ['operation' => $operation, 'arguments' => (object) $arguments]], $ability)
        ->assertOk()
        ->json('result');
    $text = $result['content'][0]['text'] ?? null;

    return [$result['isError'], json_decode((string) $text, true) ?? $text];
}

it('does not exist until the admin turns it on', function () {
    SystemSettings::save(['mcp_enabled' => false]);

    mcp($this->user, 'tools/list')->assertNotFound();
    $this->getJson('/api/v1/mcp')->assertNotFound();
});

it('does not even ask for a token while it is off', function () {
    SystemSettings::save(['mcp_enabled' => false]);

    $this->postJson('/api/v1/mcp')->assertNotFound();
    $this->withToken('not-a-real-token')->postJson('/api/v1/mcp')->assertNotFound();
});

it('only accepts tokens made for it', function () {
    $this->postJson('/api/v1/mcp')->assertUnauthorized();
    mcp($this->user, 'tools/list', ability: 'quick-entry')->assertForbidden();
    mcp($this->user, 'tools/list')->assertOk();
    mcp($this->user, 'tools/list', ability: '*')->assertOk();
});

it('keeps MCP tokens out of the rest of the API', function () {
    $token = $this->user->createToken('AI', ['mcp'])->plainTextToken;

    $this->withToken($token)->getJson('/api/v1/user')->assertForbidden();
    $this->withToken($token)->postJson('/api/v1/tokens', ['name' => 'More', 'abilities' => ['*']])->assertForbidden();
});

it('gives read only tokens no way to change anything', function () {
    $tools = fn (string $ability) => array_column(mcp($this->user, 'tools/list', ability: $ability)->json('result.tools'), 'name');

    expect($tools('mcp'))->toBe(['describe_operations', 'read_data', 'save_data', 'delete_data'])
        ->and($tools('mcp-read'))->toBe(['describe_operations', 'read_data']);

    [$failed, $ledgers] = runOperation($this->user, 'read_data', 'list_ledgers', ability: 'mcp-read');
    expect($failed)->toBeFalse()->and($ledgers['data'][0]['id'])->toBe($this->ledger->id);

    $call = fn (string $tool) => mcp($this->user, 'tools/call', ['name' => $tool, 'arguments' => [
        'operation' => 'create_tag', 'arguments' => ['ledger_id' => $this->ledger->id, 'name' => 'Trip'],
    ]], 'mcp-read');
    expect($call('save_data')->json('error.message'))->toContain('not found')
        ->and($call('read_data')->json('result.isError'))->toBeTrue()
        ->and($this->ledger->tags()->count())->toBe(0);
});

it('records, finds, changes, deletes and restores a transaction', function () {
    $account = Account::factory()->for($this->ledger)->create();
    $ledgerId = $this->ledger->id;
    $split = ['type' => 'withdrawal', 'date' => '2026-11-02', 'description' => 'Coffee', 'amount' => '4.50', 'source_id' => $account->id, 'destination_name' => 'Cafe', 'category_name' => 'Eating out'];

    [$failed, $created] = runOperation($this->user, 'save_data', 'create_transaction', ['ledger_id' => $ledgerId, 'transactions' => [$split]]);
    expect($failed)->toBeFalse();
    $group = ['ledger_id' => $ledgerId, 'transaction_group_id' => $created['data']['id']];

    [, $found] = runOperation($this->user, 'read_data', 'list_transactions', ['ledger_id' => $ledgerId, 'type' => ['withdrawal'], 'start' => '2026-11-01', 'per_page' => 5]);
    expect($found['data'])->toHaveCount(1)
        ->and($found['data'][0]['group_id'])->toBe($group['transaction_group_id'])
        ->and($found['meta']['per_page'])->toBe(5);

    [$failed] = runOperation($this->user, 'save_data', 'update_transaction', [...$group, 'transactions' => [[...$split, 'amount' => '5.25']]]);
    expect($failed)->toBeFalse();
    [, $shown] = runOperation($this->user, 'read_data', 'get_transaction', $group);
    expect($shown['data']['transactions'][0]['amount'])->toBe('5.25');

    expect(runOperation($this->user, 'delete_data', 'delete_transaction', $group))->toBe([false, 'Done.'])
        ->and($this->ledger->transactionGroups()->count())->toBe(0);
    runOperation($this->user, 'save_data', 'restore_transaction', $group);
    expect($this->ledger->transactionGroups()->count())->toBe(1);
});

it('applies ledger roles and hides other ledgers', function () {
    $viewer = User::factory()->create();
    $this->ledger->addMember($viewer, LedgerRole::Viewer);
    $arguments = ['ledger_id' => $this->ledger->id, 'name' => 'Trip'];

    [$failed, $error] = runOperation($viewer, 'save_data', 'create_tag', $arguments);
    expect($failed)->toBeTrue()->and($error['status'])->toBe(403);

    [$failed, $error] = runOperation(User::factory()->create(), 'read_data', 'list_tags', ['ledger_id' => $this->ledger->id]);
    expect($failed)->toBeTrue()->and($error)->not->toHaveKey('trace');
    expect($this->ledger->tags()->count())->toBe(0);
});

it('passes on validation errors and refuses arguments it does not know', function () {
    [$failed, $error] = runOperation($this->user, 'save_data', 'create_transaction', ['ledger_id' => $this->ledger->id, 'transactions' => [['type' => 'withdrawal']]]);
    expect($failed)->toBeTrue()->and($error['errors'])->toHaveKey('transactions.0.amount');

    [$failed, $error] = runOperation($this->user, 'read_data', 'list_transactions', ['ledger_id' => $this->ledger->id, 'categroy_id' => 'x']);
    expect($failed)->toBeTrue()->and($error)->toContain('category_id');

    [$failed] = runOperation($this->user, 'read_data', 'get_ledger', ['ledger_id' => '../user']);
    expect($failed)->toBeTrue();
});

it('only deletes in bulk through the delete tool', function () {
    $account = Account::factory()->for($this->ledger)->create();
    [, $created] = runOperation($this->user, 'save_data', 'add_quick_entry', ['ledger_id' => $this->ledger->id, 'amount' => '10', 'description' => 'Lunch', 'account_id' => $account->id]);
    $arguments = ['ledger_id' => $this->ledger->id, 'transaction_ids' => [$this->ledger->transactionGroups()->firstOrFail()->transactions()->firstOrFail()->id]];

    [$failed] = runOperation($this->user, 'save_data', 'bulk_edit_transactions', [...$arguments, 'action' => 'delete_transaction']);
    expect($failed)->toBeTrue()->and($this->ledger->transactionGroups()->count())->toBe(1);

    [$failed] = runOperation($this->user, 'delete_data', 'bulk_delete_transactions', $arguments);
    expect($failed)->toBeFalse()->and($this->ledger->transactionGroups()->count())->toBe(0);
});

it('uploads and downloads files', function () {
    Storage::fake(config('ledgerfly.attachments.disk'));
    $account = Account::factory()->for($this->ledger)->create();
    $png = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    $attach = fn (array $file) => runOperation($this->user, 'save_data', 'add_attachment', [
        'ledger_id' => $this->ledger->id, 'attachable_type' => 'account', 'attachable_id' => $account->id, 'file' => $file,
    ]);
    $download = fn (string $id) => mcp($this->user, 'tools/call', ['name' => 'read_data', 'arguments' => [
        'operation' => 'download_attachment', 'arguments' => ['ledger_id' => $this->ledger->id, 'attachment_id' => $id],
    ]])->json('result.content.0');

    [$failed, $image] = $attach(['name' => 'receipt.png', 'base64' => base64_encode($png)]);
    expect($failed)->toBeFalse()
        ->and($download($image['data']['id']))->toMatchArray(['type' => 'image', 'mimeType' => 'image/png', 'data' => base64_encode($png)]);

    [, $pdf] = $attach(['name' => 'contract.pdf', 'text' => "%PDF-1.4\n%%EOF"]);
    expect($download($pdf['data']['id'])['resource']['mimeType'])->toBe('application/pdf');

    expect($attach(['name' => 'broken.png', 'base64' => '***'])[0])->toBeTrue();
});

it('imports a statement and exports it as CSV', function () {
    Storage::fake(config('ledgerfly.attachments.disk'));
    $account = Account::factory()->for($this->ledger)->create();

    [, $upload] = runOperation($this->user, 'save_data', 'upload_import', [
        'ledger_id' => $this->ledger->id,
        'file' => ['name' => 'bank.csv', 'text' => "date,description,amount\n2026-11-01,Groceries,-20.00\n"],
    ]);
    $import = [
        'ledger_id' => $this->ledger->id, 'import_id' => $upload['data']['id'], 'account_id' => $account->id,
        'columns' => $upload['data']['suggested_columns'], 'has_header' => true, 'date_format' => 'Y-m-d',
    ];
    [, $preview] = runOperation($this->user, 'read_data', 'preview_import', $import);
    expect($preview['meta'])->toMatchArray(['total' => 1, 'invalid' => 0])
        ->and($this->ledger->transactionGroups()->count())->toBe(0);

    runOperation($this->user, 'save_data', 'run_import', $import);
    [$failed, $csv] = runOperation($this->user, 'read_data', 'export_transactions', ['ledger_id' => $this->ledger->id]);
    expect($failed)->toBeFalse()->and($csv)->toContain('Groceries');
});

it('describes operations', function () {
    $result = mcp($this->user, 'tools/call', ['name' => 'describe_operations', 'arguments' => ['operations' => ['create_account', 'nope']]])->json('result.content.0.text');

    expect(json_decode($result, true))
        ->nope->toHaveKey('error')
        ->create_account->tool->toBe('save_data')
        ->create_account->arguments->required->toBe(['ledger_id', 'type', 'name']);
});

it('covers every endpoint that is not left out on purpose', function () {
    $leftOut = [
        // Signing in and account security
        'GET auth/config', 'POST auth/tokens', 'DELETE auth/tokens/current', 'GET tokens', 'POST tokens', 'DELETE tokens/{token}',
        'PATCH user/profile', 'PUT user/password',
        // Who has access to what
        'GET admin/settings', 'PATCH admin/settings', 'POST admin/settings/test-mail',
        'GET invitations/{token}', 'POST invitations/{token}/accept',
        'GET ledgers/{ledger}/invitations', 'POST ledgers/{ledger}/invitations', 'DELETE ledgers/{ledger}/invitations/{invitation}',
        'PATCH ledgers/{ledger}/members/{member}', 'DELETE ledgers/{ledger}/members/{member}',
        // Sends data elsewhere
        'GET ledgers/{ledger}/webhooks', 'POST ledgers/{ledger}/webhooks', 'PATCH ledgers/{ledger}/webhooks/{webhook}', 'DELETE ledgers/{ledger}/webhooks/{webhook}',
        'POST ledgers/{ledger}/webhooks/{webhook}/secret', 'GET ledgers/{ledger}/webhooks/{webhook}/deliveries', 'POST ledgers/{ledger}/webhooks/{webhook}/deliveries/{delivery}/redeliver',
        'GET notification-settings', 'PATCH notification-settings', 'POST notification-settings/ntfy-test', 'POST push-subscriptions', 'DELETE push-subscriptions',
        // Cannot be undone
        'DELETE ledgers/{ledger}',
        // The MCP endpoint itself
        'GET mcp', 'POST mcp', 'DELETE mcp',
    ];
    $key = fn (string $method, string $uri) => $method.' '.str_replace('api/v1/', '', $uri);

    $covered = [];
    foreach (app(OperationCatalog::class)->all() as $operation) {
        $route = Route::getRoutes()->match(Request::create('/api/v1/'.preg_replace('/\{\w+\}/', 'x', $operation->uri), $operation->method));
        $covered[] = $key($route->methods()[0], $route->uri());

        // Everything that only reads over GET belongs to the read tool, and nothing that changes data does.
        expect($operation->kind === OperationKind::Read)->toBe($operation->method === 'GET' || in_array($operation->name, ['test_rule', 'preview_import', 'project_investment'], true));
    }

    $endpoints = collect(Route::getRoutes()->getRoutes())
        ->filter(fn ($route) => str_starts_with($route->uri(), 'api/v1/') && ! str_starts_with((string) $route->getActionName(), 'Laravel\Fortify'))
        ->map(fn ($route) => $key($route->methods()[0], $route->uri()));

    expect($endpoints->diff([...$covered, ...$leftOut])->values()->all())->toBe([])
        ->and(collect($leftOut)->intersect($covered)->values()->all())->toBe([])
        ->and(collect($leftOut)->diff($endpoints)->values()->all())->toBe([]);
});

it('accepts the documented fields of the main create operations', function () {
    $account = Account::factory()->for($this->ledger)->create();
    $currency = $account->currency_id;
    $create = function (string $operation, array $arguments) {
        [$failed, $result] = runOperation($this->user, 'save_data', $operation, ['ledger_id' => $this->ledger->id, ...$arguments]);
        expect($failed)->toBeFalse("{$operation}: ".json_encode($result));

        return $result['data'];
    };

    $create('create_account', ['type' => 'liability', 'name' => 'Car loan', 'currency_id' => $currency, 'liability_type' => 'loan', 'liability_direction' => 'owed', 'interest' => 4.5, 'interest_period' => 'yearly', 'opening_balance' => '-5000', 'opening_balance_date' => '2026-01-01']);
    $create('create_category', ['name' => 'Pets']);
    $create('create_tag', ['name' => 'Trip', 'date' => '2026-05-01']);
    $budget = $create('create_budget', ['name' => 'Food', 'auto_budget_type' => 'reset', 'auto_budget_currency_id' => $currency, 'auto_budget_amount' => '300', 'auto_budget_period' => 'monthly']);
    $create('set_budget_limit', ['budget_id' => $budget['id'], 'currency_id' => $currency, 'start_date' => '2026-01-01', 'end_date' => '2026-01-31', 'amount' => '250']);
    $create('create_bill', ['name' => 'Internet', 'currency_id' => $currency, 'amount_min' => '30', 'amount_max' => '30', 'date' => '2026-01-05', 'repeat_freq' => 'monthly', 'object_group' => 'Home']);
    $goal = $create('create_piggy_bank', ['name' => 'Holiday', 'currency_id' => $currency, 'account_ids' => [$account->id], 'target_amount' => '1000']);
    $create('create_recurring_transaction', [
        'type' => 'withdrawal', 'title' => 'Rent', 'first_date' => '2027-01-01', 'repetition' => ['type' => 'monthly', 'moment' => '1', 'weekend' => 'before'],
        'transactions' => [['description' => 'Rent', 'amount' => '900', 'source_id' => $account->id, 'destination_name' => 'Landlord']],
    ]);
    $investment = $create('create_investment', ['name' => 'Index fund', 'kind' => 'etf', 'currency_id' => $currency, 'purchase' => ['amount' => '100', 'units' => '2', 'date' => '2026-02-01']]);
    $create('record_investment_event', ['investment_id' => $investment['id'], 'type' => 'valuation', 'date' => '2026-03-01', 'price' => '60']);
    $group = $create('create_rule_group', ['title' => 'Default']);
    $rule = $create('create_rule', ['rule_group_id' => $group['id'], 'title' => 'Coffee', 'triggers' => [['type' => 'description_contains', 'value' => 'coffee']], 'actions' => [['type' => 'add_tag', 'value' => 'coffee']]]);
    $create('apply_rule', ['rule_id' => $rule['id']]);
    $create('set_exchange_rate', ['from_currency_id' => $currency, 'to_currency_id' => Currency::query()->whereKeyNot($currency)->firstOrFail()->id, 'date' => '2026-01-01', 'rate' => '1.1']);

    expect($goal['name'])->toBe('Holiday');
});
