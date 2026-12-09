<?php

namespace App\Http\Controllers\Auth;

use App\Actions\Fortify\CreateNewUser;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;

class AuthConfigController extends Controller
{
    /**
     * Public facts the sign-in screens need before anyone is signed in.
     */
    public function __invoke(): JsonResponse
    {
        return response()->json(['data' => [
            'registration_open' => CreateNewUser::isOpenFor(null),
            'demo' => $this->demoCredentials(),
        ]]);
    }

    /**
     * @return array{email: string, password: string}|null
     */
    private function demoCredentials(): ?array
    {
        $password = config('ledgerfly.demo.password');

        if (! config('ledgerfly.demo.show_credentials') || ! is_string($password) || $password === '') {
            return null;
        }

        return ['email' => config()->string('ledgerfly.demo.email'), 'password' => $password];
    }
}
