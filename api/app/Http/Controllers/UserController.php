<?php

namespace App\Http\Controllers;

use App\Http\Requests\UpdatePreferencesRequest;
use App\Http\Resources\UserResource;
use App\Models\User;
use Illuminate\Container\Attributes\CurrentUser;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Rules\Password;

class UserController extends Controller
{
    public function show(#[CurrentUser] User $user): UserResource
    {
        return new UserResource($user);
    }

    public function updatePreferences(UpdatePreferencesRequest $request, #[CurrentUser] User $user): UserResource
    {
        $user->update([
            'preferences' => array_merge($user->preferences ?? [], $request->validated()),
        ]);

        return new UserResource($user);
    }

    public function updateProfile(Request $request, #[CurrentUser] User $user): UserResource
    {
        $validated = $request->validate([
            'name' => ['required', 'string', 'max:255'],
            'email' => ['required', 'string', 'email', 'max:255', Rule::unique('users')->ignore($user->id)],
        ]);

        $user->forceFill($validated)->save();

        return new UserResource($user);
    }

    /**
     * Changes the password for token clients, which have no session for the Fortify routes. Every other
     * API token is revoked, so a lost device stops working once the password changes.
     */
    public function updatePassword(Request $request, #[CurrentUser] User $user): Response
    {
        $validated = $request->validate([
            'current_password' => ['required', 'string', 'current_password:sanctum'],
            'password' => ['required', 'string', Password::default(), 'confirmed'],
        ], ['current_password.current_password' => __('The provided password does not match your current password.')]);

        $user->forceFill(['password' => Hash::make($validated['password'])])->save();
        $user->tokens()->where('id', '!=', $user->currentAccessToken()->id ?? null)->delete();

        return response()->noContent();
    }
}
