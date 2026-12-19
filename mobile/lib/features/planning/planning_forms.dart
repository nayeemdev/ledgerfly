import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/form_fields.dart';
import '../../shared/format.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';

const _frequencies = {
  'daily': 'Daily',
  'weekly': 'Weekly',
  'monthly': 'Monthly',
  'quarterly': 'Quarterly',
  'half_year': 'Every half year',
  'yearly': 'Yearly',
};

const _autoTypes = {
  'none': 'Off, I set it myself',
  'reset': 'Same amount every period',
  'rollover': 'Carry over what is left',
  'adjusted': 'Subtract overspending',
};

Widget _field(String label, Widget child, {bool required = false}) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldLabel(label, required: required),
      child,
    ],
  ),
);

Currency _currencyOf(String? id, List<Currency> currencies, Currency fallback) =>
    currencies.where((currency) => currency.id == id).firstOrNull ?? fallback;

Widget _currencyPicker(List<Currency> currencies, String selected, ValueChanged<String> onPick) => currencies.isEmpty
    ? const SizedBox.shrink()
    : _field(
        'Currency',
        QuickPicks(
          items: [for (final currency in currencies) (label: currency.code, hint: null, active: currency.id == selected, leading: null)],
          onPick: (index) => onPick(currencies[index].id),
        ),
      );

Future<bool> showBudgetSheet(BuildContext context, {Budget? budget}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: budget == null ? 'New budget' : 'Edit ${budget.name}',
    builder: (_) => _BudgetForm(budget: budget),
  );
  return saved == true;
}

class _BudgetForm extends ConsumerStatefulWidget {
  const _BudgetForm({this.budget});

  final Budget? budget;

  @override
  ConsumerState<_BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends ConsumerState<_BudgetForm> {
  late final _name = TextEditingController(text: widget.budget?.name);
  late final _amount = TextEditingController(text: widget.budget?.autoAmount ?? '');
  late String _auto = widget.budget?.autoType ?? 'none';
  late String _period = widget.budget?.autoPeriod ?? 'monthly';
  late String? _currencyId = widget.budget?.autoCurrency?.id;
  late bool _active = widget.budget?.active ?? true;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final automatic = _auto != 'none';
    final body = {
      'name': _name.text.trim(),
      'active': _active,
      'auto_budget_type': automatic ? _auto : null,
      'auto_budget_amount': automatic ? _amount.text.trim() : null,
      'auto_budget_period': automatic ? _period : null,
      'auto_budget_currency_id': automatic ? (_currencyId ?? ledger.currency.id) : null,
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (widget.budget == null) {
        await api.post(ledgerPath(ledger, 'budgets'), body);
      } else {
        await api.patch(ledgerPath(ledger, 'budgets/${widget.budget!.id}'), body);
      }
      refreshLedgerData(ref.invalidate);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(currentLedgerProvider);
    final currencies = ref.watch(currenciesProvider).value ?? const <Currency>[];
    final selected = _currencyId ?? ledger.currency.id;
    final code = _currencyOf(selected, currencies, ledger.currency).code;
    final automatic = _auto != 'none';
    final ready = _name.text.trim().isNotEmpty && (!automatic || (double.tryParse(_amount.text.trim()) ?? 0) > 0) && !_saving;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(
            'Name',
            TextField(
              controller: _name,
              autofocus: widget.budget == null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Groceries, Fun...'),
            ),
            required: true,
          ),
          _field(
            'Automatic amount',
            QuickPicks(
              items: [
                for (final MapEntry(:key, :value) in _autoTypes.entries) (label: value, hint: null, active: key == _auto, leading: null),
              ],
              onPick: (index) => setState(() => _auto = _autoTypes.keys.elementAt(index)),
            ),
          ),
          if (automatic) ...[
            _field(
              'Amount',
              TextField(
                controller: _amount,
                keyboardType: decimalKeyboard,
                onChanged: (_) => setState(() {}),
                decoration: moneyDecoration(code),
              ),
              required: true,
            ),
            _field(
              'Every',
              QuickPicks(
                items: [
                  for (final MapEntry(:key, :value) in _frequencies.entries)
                    (label: value, hint: null, active: key == _period, leading: null),
                ],
                onPick: (index) => setState(() => _period = _frequencies.keys.elementAt(index)),
              ),
            ),
            _currencyPicker(currencies, selected, (id) => setState(() => _currencyId = id)),
          ],
          if (widget.budget != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SwitchRow(label: 'Active', value: _active, onChanged: (value) => setState(() => _active = value)),
            ),
          const SizedBox(height: 14),
          FilledButton(onPressed: ready ? _save : null, child: Text(_saving ? 'Saving...' : 'Save')),
        ],
      ),
    );
  }
}

enum AmountTarget { limit, available }

/// Sets this month's spending limit for a budget, or the amount available to budget.
Future<bool> showMonthAmountSheet(
  BuildContext context, {
  required AmountTarget target,
  Budget? budget,
  Currency? currency,
  String initial = '',
}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: target == AmountTarget.limit ? 'Limit for ${budget!.name}' : 'Available to budget',
    builder: (_) => _MonthAmountForm(target: target, budget: budget, currency: currency, initial: initial),
  );
  return saved == true;
}

class _MonthAmountForm extends ConsumerStatefulWidget {
  const _MonthAmountForm({required this.target, this.budget, this.currency, required this.initial});

  final AmountTarget target;
  final Budget? budget;
  final Currency? currency;
  final String initial;

  @override
  ConsumerState<_MonthAmountForm> createState() => _MonthAmountFormState();
}

class _MonthAmountFormState extends ConsumerState<_MonthAmountForm> {
  late final _amount = TextEditingController(text: widget.initial);
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final currency = widget.currency ?? ledger.currency;
    final (start, end) = Dates.thisMonth();
    final body = {'currency_id': currency.id, 'start_date': isoDate(start), 'end_date': isoDate(end), 'amount': _amount.text.trim()};
    setState(() => _saving = true);
    try {
      final path = widget.target == AmountTarget.limit ? 'budgets/${widget.budget!.id}/limits' : 'available-budgets';
      await ref.read(apiProvider).post(ledgerPath(ledger, path), body);
      refreshLedgerData(ref.invalidate);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final currency = widget.currency ?? ref.watch(currentLedgerProvider).currency;
    final (start, _) = Dates.thisMonth();
    final ready = (double.tryParse(_amount.text.trim()) ?? -1) >= 0 && _amount.text.trim().isNotEmpty && !_saving;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.target == AmountTarget.limit
                ? 'The most you want to spend in ${monthName(start)}.'
                : 'Usually your expected income for ${monthName(start)}.',
            style: TextStyle(color: palette.muted, height: 1.4),
          ),
          const SizedBox(height: 20),
          const FieldLabel('Amount', required: true),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: decimalKeyboard,
            onChanged: (_) => setState(() {}),
            decoration: moneyDecoration(currency.code),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: ready ? _save : null, child: Text(_saving ? 'Saving...' : 'Save')),
        ],
      ),
    );
  }
}

String monthName(DateTime date) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][date.month - 1];

Future<bool> showBillSheet(BuildContext context, {Bill? bill}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: bill == null ? 'New bill' : 'Edit ${bill.name}',
    builder: (_) => _BillForm(bill: bill),
  );
  return saved == true;
}

class _BillForm extends ConsumerStatefulWidget {
  const _BillForm({this.bill});

  final Bill? bill;

  @override
  ConsumerState<_BillForm> createState() => _BillFormState();
}

class _BillFormState extends ConsumerState<_BillForm> {
  late final _name = TextEditingController(text: widget.bill?.name);
  late final _min = TextEditingController(text: widget.bill?.amountMin ?? '');
  late final _max = TextEditingController(text: widget.bill?.amountMax ?? '');
  late final _skip = TextEditingController(text: (widget.bill?.skip ?? 0) == 0 ? '' : '${widget.bill!.skip}');
  late final _group = TextEditingController(text: widget.bill?.group);
  late final _notes = TextEditingController(text: widget.bill?.notes);
  late String _frequency = widget.bill?.repeatFreq ?? 'monthly';
  late String? _currencyId = widget.bill?.currency.id;
  late DateTime _date = widget.bill?.date ?? DateTime.now();
  late DateTime? _endDate = widget.bill?.endDate;
  late bool _active = widget.bill?.active ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final controller in [_name, _min, _max, _skip, _group, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final body = {
      'name': _name.text.trim(),
      'currency_id': _currencyId ?? ledger.currency.id,
      'amount_min': _min.text.trim(),
      'amount_max': _max.text.trim().isEmpty ? _min.text.trim() : _max.text.trim(),
      'date': isoDate(_date),
      'repeat_freq': _frequency,
      'skip': int.tryParse(_skip.text.trim()) ?? 0,
      'end_date': _endDate == null ? null : isoDate(_endDate!),
      'object_group': _group.text.trim(),
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      'active': _active,
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (widget.bill == null) {
        await api.post(ledgerPath(ledger, 'bills'), body);
      } else {
        await api.patch(ledgerPath(ledger, 'bills/${widget.bill!.id}'), body);
      }
      refreshLedgerData(ref.invalidate);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(currentLedgerProvider);
    final currencies = ref.watch(currenciesProvider).value ?? const <Currency>[];
    final selected = _currencyId ?? ledger.currency.id;
    final code = _currencyOf(selected, currencies, ledger.currency).code;
    final ready = _name.text.trim().isNotEmpty && (double.tryParse(_min.text.trim()) ?? 0) > 0 && !_saving;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(
            'Name',
            TextField(
              controller: _name,
              autofocus: widget.bill == null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Rent, Netflix...'),
            ),
            required: true,
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  'Lowest amount',
                  TextField(
                    controller: _min,
                    keyboardType: decimalKeyboard,
                    onChanged: (_) => setState(() {}),
                    decoration: moneyDecoration(code),
                  ),
                  required: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _field(
                  'Highest amount',
                  TextField(
                    controller: _max,
                    keyboardType: decimalKeyboard,
                    decoration: moneyDecoration(code, hint: 'Same'),
                  ),
                ),
              ),
            ],
          ),
          _currencyPicker(currencies, selected, (id) => setState(() => _currencyId = id)),
          _field(
            'Next due date',
            DateField(value: _date, placeholder: 'Pick a date', onChanged: (date) => setState(() => _date = date ?? _date)),
            required: true,
          ),
          _field(
            'Repeats',
            QuickPicks(
              items: [
                for (final MapEntry(:key, :value) in _frequencies.entries)
                  (label: value, hint: null, active: key == _frequency, leading: null),
              ],
              onPick: (index) => setState(() => _frequency = _frequencies.keys.elementAt(index)),
            ),
          ),
          _field(
            'Skip',
            TextField(
              controller: _skip,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: '0, or 1 for every other period'),
            ),
          ),
          _field('Ends on', DateField(value: _endDate, placeholder: 'Never', onChanged: (date) => setState(() => _endDate = date))),
          _field(
            'Group',
            TextField(
              controller: _group,
              decoration: const InputDecoration(hintText: 'Optional'),
            ),
          ),
          _field('Notes', TextField(controller: _notes, maxLines: 3, minLines: 2, textCapitalization: TextCapitalization.sentences)),
          if (widget.bill != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SwitchRow(label: 'Active', value: _active, onChanged: (value) => setState(() => _active = value)),
            ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: ready ? _save : null,
            child: Text(_saving ? 'Saving...' : (widget.bill == null ? 'Create bill' : 'Save changes')),
          ),
        ],
      ),
    );
  }
}
