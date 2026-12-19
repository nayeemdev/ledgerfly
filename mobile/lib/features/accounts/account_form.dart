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

const _assetRoles = {
  'default': 'Checking',
  'savings': 'Savings',
  'cash_wallet': 'Cash wallet',
  'credit_card': 'Credit card',
  'shared': 'Shared',
  'investment': 'Investment',
};

const _liabilityKinds = {'loan': 'Loan', 'debt': 'Debt', 'mortgage': 'Mortgage'};
const _liabilityDirections = {'owed': 'I owe this', 'lent': 'I am owed this'};
const _interestPeriods = {'daily': 'Per day', 'monthly': 'Per month', 'yearly': 'Per year'};

const _typeNames = {'asset': 'account', 'liability': 'liability', 'expense': 'expense account', 'revenue': 'revenue account'};

/// Opens the account form. Returns true once the account has been created or changed.
Future<bool> showAccountSheet(BuildContext context, {required String type, Account? account}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: account == null ? 'New ${_typeNames[type]}' : 'Edit ${account.name}',
    builder: (_) => AccountForm(type: type, account: account),
  );
  return saved == true;
}

class AccountForm extends ConsumerStatefulWidget {
  const AccountForm({super.key, required this.type, this.account});

  final String type;
  final Account? account;

  @override
  ConsumerState<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<AccountForm> {
  late final _name = TextEditingController(text: widget.account?.name);
  late final _opening = TextEditingController(text: widget.account?.openingBalance ?? '');
  late final _interest = TextEditingController(text: _plain(widget.account?.interest));
  late final _payDay = TextEditingController(text: widget.account?.paymentDay?.toString() ?? '');
  late final _lowBalance = TextEditingController(text: widget.account?.lowBalanceThreshold ?? '');
  late final _iban = TextEditingController(text: widget.account?.iban);
  late final _bic = TextEditingController(text: widget.account?.bic);
  late final _number = TextEditingController(text: widget.account?.accountNumber);
  late final _group = TextEditingController(text: widget.account?.group);
  late final _notes = TextEditingController(text: widget.account?.notes);

  late String _role = widget.account?.role ?? 'default';
  late String _kind = widget.account?.type == 'liability' ? widget.account?.role ?? 'loan' : 'loan';
  late String _direction = widget.account?.liabilityDirection ?? 'owed';
  late String _period = widget.account?.interestPeriod ?? 'yearly';
  late String? _currencyId = widget.account?.currency?.id;
  late DateTime _openingDate = DateTime.tryParse(widget.account?.openingBalanceDate ?? '') ?? DateTime.now();
  late bool _includeNetWorth = widget.account?.includeNetWorth ?? true;
  late bool _active = widget.account?.active ?? true;
  bool _saving = false;

  bool get _own => widget.type == 'asset' || widget.type == 'liability';
  bool get _editing => widget.account != null;

  static String _plain(String? value) {
    final number = double.tryParse(value ?? '');
    if (number == null) return '';
    return number == number.roundToDouble() ? number.toInt().toString() : number.toString();
  }

  @override
  void dispose() {
    for (final controller in [_name, _opening, _interest, _payDay, _lowBalance, _iban, _bic, _number, _group, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _blank(TextEditingController controller) => controller.text.trim().isEmpty ? null : controller.text.trim();

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final api = ref.read(apiProvider);
    final opening = _blank(_opening);
    final interest = _blank(_interest);
    final body = <String, Object?>{
      if (!_editing) 'type': widget.type,
      'name': _name.text.trim(),
      'notes': _blank(_notes),
      'object_group': _group.text.trim(),
      'currency_id': _currencyId ?? ledger.currency.id,
      if (_editing) 'active': _active,
      if (_own) ...{
        'include_net_worth': _includeNetWorth,
        'opening_balance': opening,
        'opening_balance_date': opening == null ? null : isoDate(_openingDate),
        'iban': _blank(_iban),
        'bic': _blank(_bic),
        'account_number': _blank(_number),
        'low_balance_threshold': _blank(_lowBalance),
      },
      if (widget.type == 'asset') ...{
        'asset_role': _role,
        'credit_card_payment_day': _role == 'credit_card' ? int.tryParse(_payDay.text.trim()) : null,
      },
      if (widget.type == 'liability') ...{
        'liability_type': _kind,
        'liability_direction': _direction,
        'interest': interest,
        'interest_period': interest == null ? null : _period,
      },
    };

    setState(() => _saving = true);
    try {
      if (_editing) {
        await api.patch(ledgerPath(ledger, 'accounts/${widget.account!.id}'), body);
      } else {
        await api.post(ledgerPath(ledger, 'accounts'), body);
      }
      refreshLedgerData(ref.invalidate);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(currentLedgerProvider);
    final currencies = ref.watch(currenciesProvider).value ?? const <Currency>[];
    final code = (currencies.where((currency) => currency.id == (_currencyId ?? ledger.currency.id)).firstOrNull ?? ledger.currency).code;
    final ready = _name.text.trim().isNotEmpty && !_saving;
    final palette = Palette.of(context);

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
              autofocus: !_editing,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: widget.type == 'liability' ? 'Loan from Rahim, Car loan...' : 'Main account, Cash...'),
            ),
            required: true,
          ),
          if (widget.type == 'asset')
            _field(
              'Kind',
              QuickPicks(
                items: [
                  for (final label in _assetRoles.values) (label: label, hint: null, active: label == _assetRoles[_role], leading: null),
                ],
                onPick: (index) => setState(() => _role = _assetRoles.keys.elementAt(index)),
              ),
            ),
          if (widget.type == 'liability') ...[
            _field('Kind', Segmented<String>(options: _liabilityKinds, value: _kind, onChanged: (kind) => setState(() => _kind = kind))),
            _field(
              'Direction',
              Segmented<String>(
                options: _liabilityDirections,
                value: _direction,
                onChanged: (direction) => setState(() => _direction = direction),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                _direction == 'lent'
                    ? 'Money you lent to someone and are waiting to get back.'
                    : 'Money you borrowed and still have to pay back.',
                style: TextStyle(color: palette.muted, fontSize: 12.5),
              ),
            ),
          ],
          if (_own && currencies.isNotEmpty)
            _field(
              'Currency',
              QuickPicks(
                items: [
                  for (final currency in currencies)
                    (label: currency.code, hint: null, active: currency.id == (_currencyId ?? ledger.currency.id), leading: null),
                ],
                onPick: (index) => setState(() => _currencyId = currencies[index].id),
              ),
            ),
          if (_own) ...[
            _field(
              widget.type == 'liability' ? 'Amount at start' : 'Opening balance',
              TextField(controller: _opening, keyboardType: decimalKeyboard, decoration: moneyDecoration(code)),
            ),
            if (_opening.text.trim().isNotEmpty || _editing)
              _field(
                'As of',
                DateField(
                  value: _openingDate,
                  placeholder: 'Pick a date',
                  onChanged: (date) => setState(() => _openingDate = date ?? _openingDate),
                ),
              ),
          ],
          if (widget.type == 'liability') ...[
            _field(
              'Interest rate (%)',
              TextField(
                controller: _interest,
                keyboardType: decimalKeyboard,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: 'Optional'),
              ),
            ),
            if (_interest.text.trim().isNotEmpty)
              _field(
                'Interest period',
                Segmented<String>(options: _interestPeriods, value: _period, onChanged: (period) => setState(() => _period = period)),
              ),
          ],
          if (widget.type == 'asset' && _role == 'credit_card')
            _field(
              'Payment day of month',
              TextField(
                controller: _payDay,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: '1 to 31'),
              ),
            ),
          if (_own)
            _field(
              'Warn me below',
              TextField(
                controller: _lowBalance,
                keyboardType: decimalKeyboard,
                decoration: moneyDecoration(code, hint: 'Optional'),
              ),
            ),
          if (_own)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: const Text('Bank details', style: TextStyle(fontWeight: FontWeight.w500)),
                children: [
                  _field('IBAN', TextField(controller: _iban, textCapitalization: TextCapitalization.characters)),
                  _field('BIC', TextField(controller: _bic, textCapitalization: TextCapitalization.characters)),
                  _field('Account number', TextField(controller: _number)),
                ],
              ),
            ),
          _field(
            'Group',
            TextField(
              controller: _group,
              decoration: const InputDecoration(hintText: 'Optional, for example Family'),
            ),
          ),
          _field('Notes', TextField(controller: _notes, maxLines: 3, minLines: 2, textCapitalization: TextCapitalization.sentences)),
          if (_own)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SwitchRow(
                label: 'Include in net worth',
                value: _includeNetWorth,
                onChanged: (value) => setState(() => _includeNetWorth = value),
              ),
            ),
          if (_editing)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SwitchRow(
                label: 'Active',
                hint: 'Inactive accounts are hidden from pickers.',
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
            ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: ready ? _save : null,
            child: Text(_saving ? 'Saving...' : (_editing ? 'Save changes' : 'Create ${_typeNames[widget.type]}')),
          ),
        ],
      ),
    );
  }
}

/// Matches the account to a statement balance. The server records any difference as a reconciliation.
Future<bool> showReconcileSheet(BuildContext context, Account account) async {
  final done = await showAppSheet<bool>(
    context,
    title: 'Reconcile ${account.name}',
    builder: (_) => _ReconcileForm(account: account),
  );
  return done == true;
}

class _ReconcileForm extends ConsumerStatefulWidget {
  const _ReconcileForm({required this.account});

  final Account account;

  @override
  ConsumerState<_ReconcileForm> createState() => _ReconcileFormState();
}

class _ReconcileFormState extends ConsumerState<_ReconcileForm> {
  final _balance = TextEditingController();
  DateTime _date = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _balance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).post(ledgerPath(ledger, 'accounts/${widget.account.id}/reconcile'), {
        'date': isoDate(_date),
        'balance': _balance.text.trim(),
      });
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
    final code = (widget.account.currency ?? ref.watch(currentLedgerProvider).currency).code;
    final ready = double.tryParse(_balance.text.trim()) != null && !_saving;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Enter the balance from your statement. Any difference is recorded as a reconciliation.',
            style: TextStyle(color: palette.muted, height: 1.4),
          ),
          const SizedBox(height: 20),
          const FieldLabel('Statement balance', required: true),
          TextField(
            controller: _balance,
            autofocus: true,
            keyboardType: decimalKeyboard,
            onChanged: (_) => setState(() {}),
            decoration: moneyDecoration(code),
          ),
          const SizedBox(height: 16),
          const FieldLabel('As of'),
          DateField(value: _date, last: DateTime.now(), onChanged: (date) => setState(() => _date = date ?? _date)),
          const SizedBox(height: 24),
          FilledButton(onPressed: ready ? _save : null, child: Text(_saving ? 'Reconciling...' : 'Reconcile')),
        ],
      ),
    );
  }
}
