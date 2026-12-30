<?php

use App\Models\Transaction;
use App\Models\User;
use Carbon\CarbonImmutable;
use Database\Seeders\DemoSeeder;

// Stepping back whole months from the 29th to the 31st used to overflow into the next month, so the
// nightly demo reset crashed on those days and left the demo empty.
it('seeds the demo ledger on any day of the month', function (string $today) {
    CarbonImmutable::setTestNow($today);

    $this->seed(DemoSeeder::class);

    expect(User::query()->count())->toBe(2)
        ->and(Transaction::query()->count())->toBeGreaterThan(50);
})->with([
    'the 30th' => '2026-12-30',
    'the 31st' => '2026-12-31',
    'end of February' => '2027-02-28',
    'leap day' => '2028-02-29',
    'a 31st after a 30 day month' => '2026-05-31',
    'the 1st' => '2027-01-01',
]);

it('makes the demo owner an administrator unless the demo is locked down', function (bool $admin) {
    config(['ledgerfly.demo.admin' => $admin]);

    $this->seed(DemoSeeder::class);

    expect(User::query()->where('is_admin', true)->count())->toBe($admin ? 1 : 0);
})->with([
    'locked down' => false,
    'open for local use' => true,
]);
