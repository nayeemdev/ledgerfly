<?php

use App\Models\User;
use Illuminate\Support\Facades\Hash;
use Laravel\Sanctum\Sanctum;

it('returns the user with default preferences', function () {
    Sanctum::actingAs(User::factory()->create(), ['*']);

    $this->getJson('/api/v1/user')
        ->assertOk()
        ->assertJsonPath('data.preferences.theme', config('ledgerfly.default_preferences.theme'))
        ->assertJsonPath('data.two_factor_enabled', false);
});

it('updates preferences', function () {
    Sanctum::actingAs(User::factory()->create(), ['*']);

    $this->patchJson('/api/v1/user/preferences', ['theme' => 'dark', 'timezone' => 'Asia/Dhaka'])
        ->assertOk()
        ->assertJsonPath('data.preferences.theme', 'dark')
        ->assertJsonPath('data.preferences.timezone', 'Asia/Dhaka');
});

it('stores which dashboard widgets are hidden', function () {
    Sanctum::actingAs(User::factory()->create(), ['*']);

    $this->patchJson('/api/v1/user/preferences', ['dashboard_hidden' => ['trend']])->assertJsonPath('data.preferences.dashboard_hidden', ['trend']);
    $this->patchJson('/api/v1/user/preferences', ['dashboard_hidden' => ['nope']])->assertJsonValidationErrors('dashboard_hidden.0');
});

it('rejects unknown preference values', function () {
    Sanctum::actingAs(User::factory()->create(), ['*']);

    $this->patchJson('/api/v1/user/preferences', ['theme' => 'neon'])->assertJsonValidationErrors('theme');
});

it('updates the name and email for token clients', function () {
    $user = User::factory()->create();
    User::factory()->create(['email' => 'taken@example.com']);
    Sanctum::actingAs($user, ['*']);

    $this->patchJson('/api/v1/user/profile', ['name' => 'New Name', 'email' => 'new@example.com'])
        ->assertOk()
        ->assertJsonPath('data.name', 'New Name')
        ->assertJsonPath('data.email', 'new@example.com');

    $this->patchJson('/api/v1/user/profile', ['name' => 'New Name', 'email' => 'taken@example.com'])->assertJsonValidationErrors('email');
});

it('changes the password after checking the current one and revokes other tokens', function () {
    $user = User::factory()->create(['password' => 'old-password-123']);
    $current = $user->createToken('this phone');
    $user->createToken('lost phone');
    $this->withToken($current->plainTextToken);

    $this->putJson('/api/v1/user/password', ['current_password' => 'wrong', 'password' => 'brand-new-pass-456', 'password_confirmation' => 'brand-new-pass-456'])
        ->assertJsonValidationErrors('current_password');
    $this->putJson('/api/v1/user/password', ['current_password' => 'old-password-123', 'password' => 'brand-new-pass-456', 'password_confirmation' => 'different'])
        ->assertJsonValidationErrors('password');

    $this->putJson('/api/v1/user/password', ['current_password' => 'old-password-123', 'password' => 'brand-new-pass-456', 'password_confirmation' => 'brand-new-pass-456'])
        ->assertNoContent();

    expect(Hash::check('brand-new-pass-456', $user->fresh()->password))->toBeTrue()
        ->and($user->tokens()->count())->toBe(1)
        ->and($user->tokens()->first()->id)->toBe($current->accessToken->id);
});
