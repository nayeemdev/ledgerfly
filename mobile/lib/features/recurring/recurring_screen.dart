import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/form_fields.dart';
import '../../shared/format.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _nth = ['First', 'Second', 'Third', 'Fourth', 'Fifth'];

const _repetitions = {
  'daily': 'Every day',
  'weekly': 'Every week',
  'monthly': 'Every month',
  'ndom': 'Weekday of the month',
  'yearly': 'Every year',
};

const _weekendHandling = {
  'keep': 'Keep the date',
  'skip': 'Skip it',
  'before': 'Do it the Friday before',
  'after': 'Do it the Monday after',
};

const _types = {'withdrawal': 'Expense', 'deposit': 'Income', 'transfer': 'Transfer'};

String describeRepetition(Repetition repetition) {
  final base = switch (repetition.type) {
    'daily' => 'Every day',
    'weekly' => 'Every ${_weekdays[((int.tryParse(repetition.moment) ?? 1) - 1).clamp(0, 6)]}',
    'monthly' => 'Monthly on day ${repetition.moment}',
    'ndom' => _describeNthWeekday(repetition.moment),
    _ => 'Every year',
  };
  return repetition.skip > 0 ? '$base, skipping ${repetition.skip}' : base;
}

String _describeNthWeekday(String moment) {
  final parts = moment.split(',');
  final nth = ((int.tryParse(parts.first) ?? 1) - 1).clamp(0, 4);
  final day = ((int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1) - 1).clamp(0, 6);
  return '${_nth[nth]} ${_weekdays[day]} of the month';
}

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  Future<void> _actions(BuildContext context, WidgetRef ref, Recurrence recurrence) async {
    final choice = await showActionSheet<String>(
      context,
      title: recurrence.title,
      actions: const [
        (icon: LucideIcons.play, label: 'Run now', value: 'run', destructive: false),
        (icon: LucideIcons.pencil, label: 'Edit', value: 'edit', destructive: false),
        (icon: LucideIcons.trash2, label: 'Delete', value: 'delete', destructive: true),
      ],
    );
    if (!context.mounted || choice == null) return;
    final ledger = ref.read(currentLedgerProvider);
    try {
      switch (choice) {
        case 'run':
          await ref.read(apiProvider).post(ledgerPath(ledger, 'recurrences/${recurrence.id}/trigger'));
          refreshLedgerData(ref.invalidate);
          if (context.mounted) showToast(context, 'Transaction created');
        case 'edit':
          await showRecurrenceSheet(context, recurrence: recurrence);
        default:
          final confirmed = await showConfirm(
            context,
            icon: LucideIcons.trash2,
            title: 'Delete ${recurrence.title}?',
            message: 'Transactions it already created stay in your history.',
            confirm: 'Delete',
          );
          if (!confirmed) return;
          await ref.read(apiProvider).delete(ledgerPath(ledger, 'recurrences/${recurrence.id}'));
          refreshLedgerData(ref.invalidate);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final recurrences = ref.watch(recurrencesProvider);
    final canEdit = ref.watch(currentLedgerProvider).canEdit;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recurring'),
        actions: [
          if (canEdit)
            IconButton(
              tooltip: 'New recurring transaction',
              icon: const Icon(LucideIcons.plus),
              onPressed: () => showRecurrenceSheet(context),
            ),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(recurrencesProvider.future),
        child: AsyncView(
          value: recurrences,
          onRetry: () => ref.invalidate(recurrencesProvider),
          builder: (items) => items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    EmptyState(
                      icon: LucideIcons.repeat,
                      title: 'Nothing repeats yet',
                      message: 'Add transactions that happen on a schedule, like rent or a salary, and they are created for you.',
                    ),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    for (final item in items)
                      ListRow(
                        leading: CategoryIcon(
                          glyph: item.active ? LucideIcons.repeat : LucideIcons.pause,
                          color: item.active ? 'violet' : 'slate',
                        ),
                        title: item.title,
                        subtitle: [
                          describeRepetition(item.repetition),
                          if (!item.active) 'Paused' else if (item.upcoming.isNotEmpty) 'Next ${formatDate(item.upcoming.first)}',
                        ].join(' · '),
                        trailing: MoneyText(
                          item.amount,
                          item.currency?.code ?? ref.watch(currentLedgerProvider).currency.code,
                          decimals: item.currency?.decimals ?? 2,
                          tone: switch (item.type) {
                            'withdrawal' => MoneyTone.negative,
                            'deposit' => MoneyTone.positive,
                            _ => MoneyTone.none,
                          },
                        ),
                        onTap: canEdit ? () => _actions(context, ref, item) : null,
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: Text('Tap one to run it now, edit it or delete it.', style: TextStyle(color: palette.subtle, fontSize: 12.5)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

Future<bool> showRecurrenceSheet(BuildContext context, {Recurrence? recurrence}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: recurrence == null ? 'New recurring transaction' : 'Edit ${recurrence.title}',
    builder: (_) => _RecurrenceForm(recurrence: recurrence),
  );
  return saved == true;
}

enum _Ends { never, date, count }

class _RecurrenceForm extends ConsumerStatefulWidget {
  const _RecurrenceForm({this.recurrence});

  final Recurrence? recurrence;

  @override
  ConsumerState<_RecurrenceForm> createState() => _RecurrenceFormState();
}

class _RecurrenceFormState extends ConsumerState<_RecurrenceForm> {
  late final Recurrence? _r = widget.recurrence;
  late final _title = TextEditingController(text: _r?.title);
  late final _description = TextEditingController(text: _r?.description);
  late final _amount = TextEditingController(text: _r?.amount ?? '');
  late final _counterparty = TextEditingController(text: _counterpartyOf(_r));
  late final _day = TextEditingController(text: _r?.repetition.type == 'monthly' ? _r!.repetition.moment : '${DateTime.now().day}');
  late final _skip = TextEditingController(text: (_r?.repetition.skip ?? 0) == 0 ? '' : '${_r!.repetition.skip}');
  late final _max = TextEditingController(text: _r?.maxOccurrences?.toString() ?? '');

  late String _type = _r?.type ?? 'withdrawal';
  late String? _ownId = _ownAccountOf(_r)?.id;
  late String? _otherOwnId = _r != null && _r.type == 'transfer' ? _r.destination.id : null;
  late NamedRef? _category = _r?.category;
  late String? _budgetId = _r?.budgetId;
  late String _repetition = _r?.repetition.type ?? 'monthly';
  late String _weekday = _initialWeekday();
  late String _nthValue = _r?.repetition.type == 'ndom' ? _r!.repetition.moment.split(',').first : '1';
  late String _weekend = _r?.repetition.weekend ?? 'keep';
  late DateTime _first = _r?.firstDate ?? DateTime.now();
  late _Ends _ends = _r?.repeatUntil != null
      ? _Ends.date
      : _r?.maxOccurrences != null
      ? _Ends.count
      : _Ends.never;
  late DateTime? _until = _r?.repeatUntil;
  late bool _active = _r?.active ?? true;
  bool _saving = false;

  String _initialWeekday() {
    final repetition = _r?.repetition;
    if (repetition?.type == 'weekly') return repetition!.moment;
    if (repetition?.type == 'ndom') return repetition!.moment.split(',').last;
    return '${DateTime.now().weekday}';
  }

  static AccountRef? _ownAccountOf(Recurrence? r) {
    if (r == null) return null;
    return switch (r.type) {
      'deposit' => r.destination,
      _ => r.source,
    };
  }

  static String _counterpartyOf(Recurrence? r) {
    if (r == null) return '';
    return switch (r.type) {
      'withdrawal' => r.destination.name,
      'deposit' => r.source.name,
      _ => '',
    };
  }

  @override
  void dispose() {
    for (final controller in [_title, _description, _amount, _counterparty, _day, _skip, _max]) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _transfer => _type == 'transfer';

  String get _moment => switch (_repetition) {
    'weekly' => _weekday,
    'monthly' => _day.text.trim(),
    'ndom' => '$_nthValue,$_weekday',
    'yearly' => isoDate(_first).substring(5),
    _ => '',
  };

  bool get _ready {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final own = _ownId != null && (!_transfer || (_otherOwnId != null && _otherOwnId != _ownId));
    final other = _transfer || _counterparty.text.trim().isNotEmpty;
    final day = int.tryParse(_day.text.trim()) ?? 0;
    return _title.text.trim().isNotEmpty &&
        _description.text.trim().isNotEmpty &&
        amount > 0 &&
        own &&
        other &&
        (_repetition != 'monthly' || (day >= 1 && day <= 31)) &&
        !_saving;
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final name = _counterparty.text.trim();
    final (sourceId, sourceName, destinationId, destinationName) = switch (_type) {
      'withdrawal' => (_ownId, null, null, name),
      'deposit' => (null, name, _ownId, null),
      _ => (_ownId, null, _otherOwnId, null),
    };
    final body = {
      'type': _type,
      'title': _title.text.trim(),
      'first_date': isoDate(_first),
      'active': _active,
      'repeat_until': _ends == _Ends.date && _until != null ? isoDate(_until!) : null,
      'max_occurrences': _ends == _Ends.count ? int.tryParse(_max.text.trim()) : null,
      'repetition': {'type': _repetition, 'moment': _moment, 'skip': int.tryParse(_skip.text.trim()) ?? 0, 'weekend': _weekend},
      'transactions': [
        {
          'description': _description.text.trim(),
          'amount': _amount.text.trim(),
          'source_id': sourceId,
          'source_name': sourceName,
          'destination_id': destinationId,
          'destination_name': destinationName,
          'category_id': _category?.id,
          'budget_id': _type == 'withdrawal' ? _budgetId : null,
        },
      ],
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (_r == null) {
        await api.post(ledgerPath(ledger, 'recurrences'), body);
      } else {
        await api.patch(ledgerPath(ledger, 'recurrences/${_r.id}'), body);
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

  Widget _picks(List<String> labels, int? selected, ValueChanged<int> onPick) => QuickPicks(
    items: [for (var i = 0; i < labels.length; i++) (label: labels[i], hint: null, active: i == selected, leading: null)],
    onPick: onPick,
  );

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(currentLedgerProvider);
    final own = ref.watch(accountsProvider('asset,liability')).value?.where((account) => account.active).toList() ?? const <Account>[];
    final suggestions = ref.watch(accountsProvider(_type == 'deposit' ? 'revenue' : 'expense')).value ?? const <Account>[];
    final categories = ref.watch(categoriesProvider).value ?? const <NamedRef>[];
    final budgets = ref.watch(budgetsProvider).value ?? const <Budget>[];
    final code = ledger.currency.code;

    final ownLabel = switch (_type) {
      'withdrawal' => 'Pay from',
      'deposit' => 'Paid into',
      _ => 'From account',
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(
            'Type',
            Segmented<String>(
              options: _types,
              value: _type,
              onChanged: (type) => setState(() {
                _type = type;
                _counterparty.clear();
              }),
            ),
          ),
          _field(
            'Title',
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Rent, Salary...'),
            ),
            required: true,
          ),
          _field(
            'Description',
            TextField(
              controller: _description,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Shown on each transaction it creates'),
            ),
            required: true,
          ),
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
            ownLabel,
            _picks(
              [for (final account in own) account.name],
              own.indexWhere((a) => a.id == _ownId),
              (i) => setState(() => _ownId = own[i].id),
            ),
            required: true,
          ),
          if (_transfer)
            _field(
              'To account',
              _picks(
                [for (final account in own) account.name],
                own.indexWhere((a) => a.id == _otherOwnId),
                (i) => setState(() => _otherOwnId = own[i].id),
              ),
              required: true,
            )
          else ...[
            _field(
              _type == 'withdrawal' ? 'Paid to' : 'Received from',
              TextField(
                controller: _counterparty,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: _type == 'withdrawal' ? 'Landlord, Netflix...' : 'Employer, Client...'),
              ),
              required: true,
            ),
            if (suggestions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _picks(
                  [for (final account in suggestions.take(12)) account.name],
                  suggestions.take(12).toList().indexWhere((a) => a.name == _counterparty.text.trim()),
                  (i) => setState(() => _counterparty.text = suggestions[i].name),
                ),
              ),
          ],
          if (categories.isNotEmpty)
            _field(
              'Category',
              _picks(
                [for (final category in categories) category.name],
                categories.indexWhere((c) => c.id == _category?.id),
                (i) => setState(() => _category = _category?.id == categories[i].id ? null : categories[i]),
              ),
            ),
          if (_type == 'withdrawal' && budgets.isNotEmpty)
            _field(
              'Budget',
              _picks(
                [for (final budget in budgets) budget.name],
                budgets.indexWhere((b) => b.id == _budgetId),
                (i) => setState(() => _budgetId = _budgetId == budgets[i].id ? null : budgets[i].id),
              ),
            ),
          _field(
            'First date',
            DateField(value: _first, placeholder: 'Pick a date', onChanged: (date) => setState(() => _first = date ?? _first)),
            required: true,
          ),
          _field(
            'Repeats',
            _picks(
              _repetitions.values.toList(),
              _repetitions.keys.toList().indexOf(_repetition),
              (i) => setState(() => _repetition = _repetitions.keys.elementAt(i)),
            ),
          ),
          if (_repetition == 'weekly' || _repetition == 'ndom') ...[
            if (_repetition == 'ndom')
              _field('Which one', _picks(_nth, (int.tryParse(_nthValue) ?? 1) - 1, (i) => setState(() => _nthValue = '${i + 1}'))),
            _field('On', _picks(_weekdays, (int.tryParse(_weekday) ?? 1) - 1, (i) => setState(() => _weekday = '${i + 1}'))),
          ],
          if (_repetition == 'monthly')
            _field(
              'Day of month',
              TextField(
                controller: _day,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: '1 to 31'),
              ),
              required: true,
            ),
          _field(
            'Skip',
            TextField(
              controller: _skip,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: '0, or 1 for every other time'),
            ),
          ),
          _field(
            'If it falls on a weekend',
            _picks(
              _weekendHandling.values.toList(),
              _weekendHandling.keys.toList().indexOf(_weekend),
              (i) => setState(() => _weekend = _weekendHandling.keys.elementAt(i)),
            ),
          ),
          _field(
            'Ends',
            Segmented<_Ends>(
              options: const {_Ends.never: 'Never', _Ends.date: 'On a date', _Ends.count: 'After'},
              value: _ends,
              onChanged: (ends) => setState(() => _ends = ends),
            ),
          ),
          if (_ends == _Ends.date)
            _field(
              'Last date',
              DateField(value: _until, placeholder: 'Pick a date', first: _first, onChanged: (date) => setState(() => _until = date)),
            ),
          if (_ends == _Ends.count)
            _field(
              'Number of times',
              TextField(
                controller: _max,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: 'For example 12'),
              ),
            ),
          if (_r != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SwitchRow(
                label: 'Active',
                hint: 'Turn off to pause it.',
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
            ),
          const SizedBox(height: 14),
          FilledButton(onPressed: _ready ? _save : null, child: Text(_saving ? 'Saving...' : (_r == null ? 'Create' : 'Save changes'))),
        ],
      ),
    );
  }
}
