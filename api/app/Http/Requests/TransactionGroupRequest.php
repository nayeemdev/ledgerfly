<?php

namespace App\Http\Requests;

use App\Enums\TransactionType;
use App\Rules\Amount;
use App\Support\Money;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

class TransactionGroupRequest extends FormRequest
{
    /**
     * @return array<string, mixed>
     */
    public function rules(): array
    {
        return [
            'title' => ['nullable', 'string', 'max:255'],
            'transactions' => ['required', 'array', 'min:1', 'max:100'],
            'transactions.*.type' => ['required', Rule::in(TransactionType::userManaged())],
            'transactions.*.date' => ['required', 'date'],
            'transactions.*.description' => ['required', 'string', 'max:255'],
            'transactions.*.amount' => ['required', Amount::positive()],
            'transactions.*.source_id' => ['nullable', 'ulid'],
            'transactions.*.source_name' => ['nullable', 'string', 'max:255'],
            'transactions.*.destination_id' => ['nullable', 'ulid'],
            'transactions.*.destination_name' => ['nullable', 'string', 'max:255'],
            'transactions.*.foreign_amount' => ['nullable', Amount::positive()],
            'transactions.*.foreign_currency_id' => ['nullable', 'required_with:transactions.*.foreign_amount', Rule::exists('currencies', 'id')],
            'transactions.*.category_id' => ['nullable', 'ulid'],
            'transactions.*.category_name' => ['nullable', 'string', 'max:255'],
            'transactions.*.budget_id' => ['nullable', 'ulid'],
            'transactions.*.bill_id' => ['nullable', 'ulid'],
            'transactions.*.tags' => ['nullable', 'array'],
            'transactions.*.tags.*' => ['nullable', 'string', 'max:255'],
            'transactions.*.notes' => ['nullable', 'string', 'max:65000'],
            'fee' => $this->isMethod('POST') ? ['nullable', 'array'] : ['prohibited'],
            'fee.amount' => ['required_with:fee', Amount::positive()],
            'fee.included' => ['sometimes', 'boolean'],
            'fee.payee' => ['nullable', 'string', 'max:255'],
            'fee.category_name' => ['nullable', 'string', 'max:255'],
        ];
    }

    /**
     * @return list<callable(Validator): void>
     */
    public function after(): array
    {
        return [
            function (Validator $validator) {
                $types = array_unique(array_column((array) $this->input('transactions', []), 'type'));

                if (count($types) > 1) {
                    $validator->errors()->add('transactions', __('All splits in a transaction must have the same type.'));
                }

                $this->validateFee($validator);
            },
        ];
    }

    private function validateFee(Validator $validator): void
    {
        $fee = $this->input('fee');

        if (! is_array($fee) || $validator->errors()->isNotEmpty()) {
            return;
        }

        $splits = (array) $this->input('transactions', []);
        $split = (array) ($splits[0] ?? []);

        if (count($splits) !== 1 || ! in_array($split['type'] ?? null, [TransactionType::Withdrawal->value, TransactionType::Transfer->value], true)) {
            $validator->errors()->add('fee', __('A fee can only be added to a single expense or transfer.'));

            return;
        }

        if (empty($split['source_id']) || ! empty($split['foreign_amount'])) {
            $validator->errors()->add('fee', __('A fee needs a source account and cannot be combined with a foreign amount.'));

            return;
        }

        $remaining = Money::of((string) $split['amount'])->sub(Money::of((string) $fee['amount']))->value;

        if (($fee['included'] ?? false) && (Money::isZero($remaining) || Money::isNegative($remaining))) {
            $validator->errors()->add('fee.amount', __('The fee must be less than the amount when it is included in it.'));
        }
    }
}
