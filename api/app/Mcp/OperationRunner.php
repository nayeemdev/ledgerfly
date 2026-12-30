<?php

namespace App\Mcp;

use App\Enums\TokenAbility;
use App\Models\PersonalAccessToken;
use App\Models\User;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Contracts\Http\Kernel;
use Illuminate\Http\Request;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Facade;
use Illuminate\Validation\ValidationException;
use Laravel\Mcp\Response;
use Symfony\Component\HttpFoundation\BinaryFileResponse;
use Symfony\Component\HttpFoundation\Response as HttpResponse;
use Symfony\Component\HttpFoundation\StreamedResponse;

/**
 * Runs an operation as a request to the API inside this process, so an AI client goes through the
 * same validation, ledger roles, rules, alerts and webhooks as the web app.
 */
final class OperationRunner
{
    private const string API_PREFIX = '/api/v1/';

    private const int MAX_RESPONSE_BYTES = 5 * 1024 * 1024;

    public function __construct(private Application $app, private Kernel $kernel) {}

    /**
     * @param  array<string, mixed>  $arguments
     */
    public function run(Operation $operation, array $arguments, User $user): Response
    {
        ['path' => $path, 'input' => $input] = $operation->resolve($arguments);
        $temporaryFile = null;

        try {
            if ($operation->file !== null) {
                $temporaryFile = $this->temporaryFile($operation->file, $input[$operation->file] ?? null);
                $input[$operation->file] = $temporaryFile;
            }

            return $this->present($this->send($this->request($operation, $path, $input), $user), $path);
        } finally {
            if ($temporaryFile !== null) {
                @unlink($temporaryFile->getPathname());
            }
        }
    }

    /**
     * @param  array<string, mixed>  $input
     */
    private function request(Operation $operation, string $path, array $input): Request
    {
        $current = $this->currentRequest();
        $url = $current->getSchemeAndHttpHost().self::API_PREFIX.$path;
        $server = ['HTTP_ACCEPT' => 'application/json', 'REMOTE_ADDR' => $current->ip()];

        if ($operation->method === 'GET') {
            return Request::create($url, 'GET', array_filter($input, fn (mixed $value) => $value !== null), server: $server);
        }

        if ($operation->file !== null) {
            $files = [$operation->file => $input[$operation->file]];

            return Request::create($url, $operation->method, array_diff_key($input, $files), files: $files, server: $server);
        }

        return Request::create($url, $operation->method, server: [...$server, 'CONTENT_TYPE' => 'application/json'], content: json_encode((object) $input, JSON_THROW_ON_ERROR));
    }

    /**
     * The API only takes full access tokens. The MCP token's own scope was already enforced by the
     * route and by which tools it can see, so the user acts without it for the nested request.
     */
    private function send(Request $request, User $user): HttpResponse
    {
        $current = $this->currentRequest();
        $token = $user->currentAccessToken();

        try {
            Auth::guard('sanctum')->setUser($user->withAccessToken((new PersonalAccessToken)->forceFill(['abilities' => [TokenAbility::Full->value]])));

            return $this->kernel->handle($request);
        } finally {
            $user->withAccessToken($token);
            $this->app->instance('request', $current);
            Facade::clearResolvedInstance('request');
        }
    }

    private function present(HttpResponse $response, string $path): Response
    {
        $content = $this->content($response);

        if (! $response->isSuccessful()) {
            $body = json_decode($content, true);

            return Response::error(json_encode([
                'status' => $response->getStatusCode(),
                'message' => $body['message'] ?? HttpResponse::$statusTexts[$response->getStatusCode()] ?? 'Error',
                ...isset($body['errors']) ? ['errors' => $body['errors']] : [],
            ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE));
        }

        if ($content === '') {
            return Response::text('Done.');
        }

        if (strlen($content) > self::MAX_RESPONSE_BYTES) {
            return Response::error('The result is too large to return here. Narrow it down with filters, or download it from the LedgerFly web app.');
        }

        $mimeType = strtolower(trim(explode(';', (string) $response->headers->get('Content-Type'))[0]));

        return match (true) {
            $mimeType === 'application/json', str_starts_with($mimeType, 'text/') => Response::text($content),
            in_array($mimeType, ['image/jpeg', 'image/png', 'image/gif', 'image/webp'], true) => Response::image($content, $mimeType),
            default => Response::blob($content)->asResource('ledgerfly://'.$path, $mimeType),
        };
    }

    private function content(HttpResponse $response): string
    {
        if (! $response instanceof StreamedResponse && ! $response instanceof BinaryFileResponse) {
            return (string) $response->getContent();
        }

        ob_start();

        try {
            $response->sendContent();
        } finally {
            $content = (string) ob_get_clean();
        }

        return $content;
    }

    private function temporaryFile(string $field, mixed $file): UploadedFile
    {
        $name = is_array($file) ? ($file['name'] ?? null) : null;
        $contents = match (true) {
            is_string($file['text'] ?? null) => $file['text'],
            is_string($file['base64'] ?? null) => base64_decode($file['base64'], true),
            default => false,
        };

        if (! is_string($name) || $name === '' || $contents === false) {
            throw ValidationException::withMessages([$field => __('Send an object with a name and either text or valid base64.')]);
        }

        $path = (string) tempnam(sys_get_temp_dir(), 'mcp');
        file_put_contents($path, $contents);

        return new UploadedFile($path, $name, test: true);
    }

    private function currentRequest(): Request
    {
        return $this->app->make('request');
    }
}
