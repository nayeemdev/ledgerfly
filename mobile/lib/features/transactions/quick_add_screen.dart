import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/format.dart';
import '../../shared/widgets.dart';
import '../accounts/accounts_screen.dart';
import '../auth/session.dart';
import '../../api/api_client.dart';
import '../categories/categories.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';
import '../messages/review_queue.dart';
import '../receipts/receipt_reader.dart';
import '../receipts/receipts.dart';
import 'outbox.dart';

/// Below this height the screen scrolls instead of squeezing the keypad.
const _minContentHeight = 700.0;

const _types = {'withdrawal': 'Expense', 'deposit': 'Income', 'transfer': 'Transfer'};

/// Adds or edits a single transaction with an on-screen keypad, so nothing needs the system keyboard but the title.
class QuickAddScreen extends ConsumerStatefulWidget {
  const QuickAddScreen({super.key, this.type = 'withdrawal', this.group, this.amount, this.title, this.draft});

  final String type;
  final TransactionGroup? group;

  /// Prefills from a widget or Siri shortcut link.
  final String? amount;
  final String? title;

  /// Prefills from a bank message, which leaves the review list once the transaction is saved.
  final MessageDraft? draft;

  @override
  ConsumerState<QuickAddScreen> createState() => _QuickAddScreenState();
}

class _QuickAddScreenState extends ConsumerState<QuickAddScreen> {
  final _title = TextEditingController();
  late String _type = widget.draft?.message.parsed.type ?? widget.type;
  String _amount = '';
  NamedRef? _category;
  String? _fromId;
  String? _toId;
  String _payee = '';
  DateTime _date = Dates.today();
  String? _budgetId;
  String _tags = '';
  String _notes = '';
  String _fee = '';
  bool _feeIncluded = false;
  String? _receipt;
  bool _saving = false;
  bool _pickedAccount = false;

  Transaction? get _editing => widget.group?.splits.first;

  @override
  void initState() {
    super.initState();
    final existing = _editing;
    if (existing == null) {
      final own = ref.read(currentLedgerProvider).defaultAccountFor(_type);
      if (_type == 'deposit') {
        _toId = own;
      } else {
        _fromId = own;
      }
      if ((double.tryParse(widget.amount ?? '') ?? 0) > 0) _amount = widget.amount!;
      _title.text = widget.title ?? '';
      if (widget.draft != null) _applyDraft(widget.draft!);
      return;
    }
    _type = existing.type;
    _amount = existing.amount;
    _title.text = existing.description;
    _category = existing.category;
    _fromId = existing.source.id;
    _toId = existing.destination.id;
    _payee = switch (_type) {
      'withdrawal' => existing.destination.name,
      'deposit' => existing.source.name,
      _ => '',
    };
    _date = existing.date;
    _budgetId = existing.budget?.id;
    _tags = existing.tags.join(', ');
    _notes = existing.notes ?? '';
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String? get _ownAccountId => _type == 'deposit' ? _toId : _fromId;

  void _setOwnAccount(String id) => setState(() {
    _pickedAccount = true;
    _type == 'deposit' ? _toId = id : _fromId = id;
  });

  void _applyDraft(MessageDraft draft) {
    final MessageDraft(:message, :account) = draft;
    final parsed = message.parsed;
    final ledger = ref.read(currentLedgerProvider);
    if (isForeign(parsed, account, ledger)) {
      _notes = '${parsed.currency} ${parsed.amount}';
    } else {
      _amount = parsed.amount;
      _fee = parsed.fee ?? '';
    }
    _title.text = _type == 'transfer' ? (parsed.incoming ? 'Cash added' : 'Cash withdrawal') : message.title;
    _payee = parsed.payee ?? '';
    _date = Dates.dateOnly(message.receivedAt);
    final own = account?.id ?? ledger.defaultAccountFor(_type);
    _fromId = parsed.incoming ? null : own;
    _toId = parsed.incoming ? own : null;
    _pickedAccount = account != null;
  }

  Future<void> _finishDraft(String ledgerId) async {
    final message = widget.draft?.message;
    if (message == null) return;
    final own = message.parsed.incoming ? _toId : _fromId;
    if (own != null) await ref.read(messageAccountsProvider.notifier).remember(message, ledgerId, own);
    await ref.read(reviewProvider.notifier).remove(message);
  }

  void _applyPick(Transaction pick) {
    setState(() {
      _amount = pick.amount;
      _title.text = pick.description;
      _category = pick.category;
      _fromId = pick.source.id;
      _toId = pick.destination.id;
      _payee = _type == 'withdrawal' ? pick.destination.name : (_type == 'deposit' ? pick.source.name : '');
      _budgetId = pick.budget?.id;
      _tags = pick.tags.join(', ');
    });
  }

  String? get _problem {
    if ((double.tryParse(_amount) ?? 0) <= 0) return 'Enter an amount';
    if (_title.text.trim().isEmpty) return 'Add a title';
    if (_type == 'transfer' && (_fromId == null || _toId == null)) return 'Choose both accounts';
    if (_ownAccountId == null && _type != 'transfer') return 'Choose an account';
    return null;
  }

  Future<void> _save() async {
    final problem = _problem;
    if (problem != null) {
      HapticFeedback.mediumImpact();
      showToast(context, problem);
      return;
    }
    final description = _title.text.trim();
    final counterparty = _payee.trim().isEmpty ? description : _payee.trim();
    final split = {
      'type': _type,
      'date': isoDate(_date),
      'description': description,
      'amount': _amount,
      if (_type == 'deposit') 'source_name': counterparty else 'source_id': _fromId,
      if (_type == 'withdrawal') 'destination_name': counterparty else 'destination_id': _toId,
      'category_name': _type == 'transfer' ? null : _category?.name,
      'budget_id': _type == 'withdrawal' ? _budgetId : null,
      'tags': _tags.split(',').map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toList(),
      'notes': _notes.trim().isEmpty ? null : _notes.trim(),
    };
    final ledger = ref.read(currentLedgerProvider);
    final api = ref.read(apiProvider);
    final feeAmount = double.tryParse(_fee) ?? 0;
    final body = {
      'transactions': [split],
      if (widget.group == null && _type != 'deposit' && feeAmount > 0) 'fee': {'amount': _fee, 'included': _feeIncluded},
    };
    setState(() => _saving = true);
    try {
      final response = widget.group != null
          ? await api.put(ledgerPath(ledger, 'transactions/${widget.group!.id}'), body)
          : await api.post(ledgerPath(ledger, 'transactions'), body);
      if (_receipt != null) await uploadReceipt(ref, (response['data'] as Json)['id'] as String, _receipt!);
      await _finishDraft(ledger.id);
      HapticFeedback.mediumImpact();
      refreshLedgerData(ref.invalidate);
      if (mounted) {
        showToast(context, widget.group == null ? '${_types[_type]} saved' : 'Transaction updated');
        closeScreen(context);
      }
    } on ApiException catch (error) {
      // No connection: keep a new entry on the device and send it once the server is reachable.
      if (error.status == null && widget.group == null) {
        await ref.read(outboxProvider.notifier).add(ledger.id, body, receiptPath: _receipt);
        await _finishDraft(ledger.id);
        HapticFeedback.mediumImpact();
        if (mounted) {
          showToast(context, 'Saved offline. It will sync when you are back online.');
          closeScreen(context);
        }
      } else if (mounted) {
        showError(context, error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Fills what is still empty, so a photo never replaces something already entered.
  Future<void> _fillFromReceipt(String path) async {
    ReceiptDetails? details;
    try {
      details = await readReceipt(path, monthFirst: Platform.localeName.startsWith('en_US'));
    } on PlatformException {
      // The photo is still attached; only the details have to be typed in.
    }
    if (!mounted || _receipt != path) return;
    final total = _amount.isEmpty ? details?.total : null;
    final shop = _title.text.trim().isEmpty ? details?.shop : null;
    final date = _date == Dates.today() ? details?.date : null;
    setState(() {
      if (total != null) _amount = total;
      if (shop != null) _title.text = shop;
      if (date != null) _date = date;
    });
    if (total != null) {
      showToast(context, 'Filled in from the receipt. Check the amount.');
    } else if (details?.total == null) {
      showToast(context, 'Receipt added. Could not read the total.');
    }
  }

  Widget _receiptField(Palette palette) => _Field(
    label: 'Receipt',
    value: _receipt == null ? null : 'Photo added',
    placeholder: 'Add a photo',
    optional: true,
    leading: Icon(
      _receipt == null ? LucideIcons.camera : LucideIcons.circleCheck,
      size: 20,
      color: _receipt == null ? palette.muted : palette.positive,
    ),
    onTap: () async {
      final photo = await pickReceipt(context);
      if (photo == null || !mounted) return;
      setState(() => _receipt = photo.path);
      if (widget.group == null) await _fillFromReceipt(photo.path);
    },
    onClear: _receipt == null ? null : () => setState(() => _receipt = null),
  );

  Widget _moreField(Palette palette, String currency) {
    final feeAmount = double.tryParse(_fee) ?? 0;
    final tagCount = _tags.split(',').where((tag) => tag.trim().isNotEmpty).length;
    final parts = [
      if (feeAmount > 0 && widget.group == null && _type != 'deposit') 'Fee ${formatMoney(_fee, currency)}',
      if (_budgetId != null) 'Budget',
      if (tagCount > 0) '$tagCount ${tagCount == 1 ? 'tag' : 'tags'}',
      if (_notes.isNotEmpty) 'Notes',
    ];
    return _Field(
      label: 'More',
      value: parts.isEmpty ? null : parts.join(', '),
      placeholder: widget.group == null && _type != 'deposit' ? 'Fee, tags, notes' : 'Tags, notes',
      optional: true,
      leading: Icon(LucideIcons.slidersHorizontal, size: 20, color: palette.muted),
      onTap: _openDetails,
    );
  }

  Future<void> _openDetails() async {
    final ledger = ref.read(currentLedgerProvider);
    final result = await showAppSheet<({String? budget, String tags, String notes, String fee, bool feeIncluded})>(
      context,
      title: 'Details',
      builder: (_) => _DetailsSheet(
        type: _type,
        budget: _budgetId,
        tags: _tags,
        notes: _notes,
        allowFee: widget.group == null && _type != 'deposit',
        fee: _fee,
        feeIncluded: _feeIncluded,
        amount: _amount,
        currency: ledger.currency.code,
      ),
    );
    if (result != null) {
      setState(() {
        _budgetId = result.budget;
        _tags = result.tags;
        _notes = result.notes;
        _fee = result.fee;
        _feeIncluded = result.feeIncluded;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final ledger = ref.watch(currentLedgerProvider);
    final accounts = ref.watch(accountsProvider('asset,liability')).value?.where((account) => account.active).toList() ?? const <Account>[];
    final picks = widget.group == null
        ? ref.watch(frequentProvider(_type)).value?.transactions ?? const <Transaction>[]
        : const <Transaction>[];
    final typeColor = switch (_type) {
      'withdrawal' => palette.negative,
      'deposit' => palette.positive,
      _ => palette.primary,
    };
    Account? find(String? id) => accounts.where((account) => account.id == id).firstOrNull;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: IconButton(icon: const Icon(LucideIcons.x, size: 22), tooltip: 'Close', onPressed: () => closeScreen(context)),
        title: Text(widget.group == null ? 'New transaction' : 'Edit transaction'),
        actions: [
          if (widget.group == null)
            IconButton(
              tooltip: 'Split into parts',
              icon: const Icon(LucideIcons.split, size: 20),
              onPressed: () => context.pushReplacement('/new/split'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: SizedBox(
                height: math.max(constraints.maxHeight, _minContentHeight),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Segmented<String>(
                        options: _types,
                        value: _type,
                        colors: {'withdrawal': palette.negative, 'deposit': palette.positive, 'transfer': palette.primary},
                        onChanged: (type) => setState(() {
                          final own = (_pickedAccount ? null : ref.read(currentLedgerProvider).defaultAccountFor(type)) ?? _ownAccountId;
                          _type = type;
                          if (type == 'deposit') _toId = own;
                          if (type == 'withdrawal') _fromId = own;
                        }),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 120),
                              child: BigAmount(
                                _amount.isEmpty ? '0' : _amount,
                                ledger.currency.code,
                                key: ValueKey(_amount),
                                size: 50,
                                color: _amount.isEmpty ? palette.subtle : typeColor,
                                decimals: ledger.currency.decimals,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 40),
                            child: TextField(
                              controller: _title,
                              textAlign: TextAlign.center,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.done,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                              decoration: const InputDecoration(hintText: 'Add title, e.g. Rickshaw'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _Field(
                                  label: switch (_type) {
                                    'deposit' => 'Paid into',
                                    'transfer' => 'From',
                                    _ => 'Paid from',
                                  },
                                  value: find(_type == 'transfer' ? _fromId : _ownAccountId)?.name,
                                  placeholder: 'Choose account',
                                  leading: Icon(LucideIcons.wallet, size: 20, color: palette.muted),
                                  onTap: () async {
                                    final id = await pickAccount(
                                      context,
                                      accounts,
                                      selected: _type == 'transfer' ? _fromId : _ownAccountId,
                                      title: _type == 'deposit' ? 'Paid into' : (_type == 'transfer' ? 'Transfer from' : 'Paid from'),
                                    );
                                    if (id != null) _type == 'transfer' ? setState(() => _fromId = id) : _setOwnAccount(id);
                                  },
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Icon(
                                  _type == 'deposit' ? LucideIcons.arrowLeft : LucideIcons.arrowRight,
                                  size: 18,
                                  color: palette.subtle,
                                ),
                              ),
                              Expanded(
                                child: _type == 'transfer'
                                    ? _Field(
                                        label: 'To',
                                        value: find(_toId)?.name,
                                        placeholder: 'Choose account',
                                        leading: Icon(LucideIcons.landmark, size: 20, color: palette.muted),
                                        onTap: () async {
                                          final id = await pickAccount(context, accounts, selected: _toId, title: 'Transfer to');
                                          if (id != null) setState(() => _toId = id);
                                        },
                                      )
                                    : _Field(
                                        label: _type == 'deposit' ? 'Received from' : 'Paid to',
                                        value: _payee.isEmpty ? null : _payee,
                                        placeholder: 'Same as title',
                                        optional: true,
                                        leading: Icon(
                                          _type == 'deposit' ? LucideIcons.briefcase : LucideIcons.store,
                                          size: 20,
                                          color: palette.muted,
                                        ),
                                        onTap: () async {
                                          final value = await showAppSheet<String>(
                                            context,
                                            title: _type == 'deposit' ? 'Who paid you?' : 'Who did you pay?',
                                            builder: (_) => _PayeeSheet(type: _type, initial: _payee),
                                          );
                                          if (value != null) setState(() => _payee = value);
                                        },
                                      ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (_type != 'transfer') ...[
                                Expanded(
                                  child: _Field(
                                    label: 'Category',
                                    value: _category?.name,
                                    placeholder: 'Choose category',
                                    leading: _category == null
                                        ? Icon(LucideIcons.layoutGrid, size: 20, color: palette.muted)
                                        : CategoryIcon(icon: _category!.icon, color: _category!.color, size: 28),
                                    onTap: () async {
                                      final picked = await pickCategory(context, selected: _category);
                                      if (picked != null) setState(() => _category = picked);
                                    },
                                    onClear: _category == null ? null : () => setState(() => _category = null),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: _Field(
                                  label: 'Date',
                                  value: formatDay(_date),
                                  leading: Icon(LucideIcons.calendar, size: 20, color: palette.muted),
                                  onTap: () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _date,
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime(2100),
                                    );
                                    if (picked != null) setState(() => _date = picked);
                                  },
                                ),
                              ),
                              if (_type == 'transfer' && widget.group == null) ...[
                                const SizedBox(width: 8),
                                Expanded(child: _receiptField(palette)),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (_type != 'transfer' && widget.group == null) ...[
                                Expanded(child: _receiptField(palette)),
                                const SizedBox(width: 8),
                              ],
                              Expanded(child: _moreField(palette, ledger.currency.code)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (picks.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      QuickPicks(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        items: [
                          for (final pick in picks)
                            (
                              label: pick.description,
                              hint: formatMoney(pick.amount, pick.currency.code),
                              active: false,
                              leading: pick.category == null
                                  ? null
                                  : CategoryIcon(icon: pick.category!.icon, color: pick.category!.color, size: 26),
                            ),
                        ],
                        onPick: (index) => _applyPick(picks[index]),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                      child: AmountKeypad(
                        onKey: (key) => setState(() => _amount = applyKey(_amount, key, decimals: ledger.currency.decimals)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _saving ? () {} : _save,
                          child: _saving
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                )
                              : Text(widget.group == null ? 'Save ${_types[_type]!.toLowerCase()}' : 'Save changes'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One labelled field under the amount. The small caption says what it is, and the value (or a hint) says what it holds.
/// Filled fields are tinted, empty ones are outlined, and optional ones say so in their hint.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.leading,
    required this.onTap,
    this.value,
    this.placeholder = 'Choose',
    this.optional = false,
    this.onClear,
  });

  final String label;
  final String? value;
  final String placeholder;
  final bool optional;
  final Widget leading;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final filled = value != null;
    return Semantics(
      button: true,
      label: '$label, ${filled ? value : placeholder}',
      excludeSemantics: true,
      child: Material(
        color: filled ? palette.primaryTint : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: filled ? Colors.transparent : (optional ? palette.border : palette.subtle)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
            child: Row(
              children: [
                SizedBox(width: 28, height: 28, child: Center(child: leading)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(fontSize: 11.5, color: palette.muted, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        filled ? value! : placeholder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: filled ? FontWeight.w700 : FontWeight.w500,
                          color: filled ? palette.foreground : palette.subtle,
                        ),
                      ),
                    ],
                  ),
                ),
                if (filled && onClear != null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClear,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(LucideIcons.x, size: 16, color: palette.muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet of your own accounts with balances. Returns the chosen account id.
Future<String?> pickAccount(BuildContext context, List<Account> accounts, {String? selected, String title = 'Choose account'}) {
  return showAppSheet<String>(
    context,
    title: title,
    builder: (context) {
      final palette = Palette.of(context);
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          for (final account in accounts)
            ListRow(
              onTap: () => Navigator.pop(context, account.id),
              leading: CategoryIcon(glyph: accountIcon(account), color: account.id == selected ? 'blue' : 'slate'),
              title: account.name,
              subtitle: roleLabel(account),
              trailing: account.id == selected
                  ? Icon(LucideIcons.circleCheck, size: 22, color: palette.primary)
                  : (account.balance == null || account.currency == null
                        ? null
                        : MoneyText(account.balance!, account.currency!.code, decimals: account.currency!.decimals)),
            ),
        ],
      );
    },
  );
}

class _PayeeSheet extends ConsumerStatefulWidget {
  const _PayeeSheet({required this.type, required this.initial});

  final String type;
  final String initial;

  @override
  ConsumerState<_PayeeSheet> createState() => _PayeeSheetState();
}

class _PayeeSheetState extends ConsumerState<_PayeeSheet> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final accountType = widget.type == 'deposit' ? 'revenue' : 'expense';
    final query = _controller.text.trim().toLowerCase();
    final names = ref.watch(accountsProvider(accountType)).value?.map((account) => account.name).toList() ?? const <String>[];
    final frequent = (ref.watch(frequentProvider(widget.type)).value?.counterparties ?? const <AccountRef>[])
        .where((account) => account.type == accountType)
        .map((account) => account.name)
        .toList();
    final options = query.isEmpty ? frequent : names.where((name) => name.toLowerCase().contains(query)).take(8).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TextField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            onSubmitted: (value) => Navigator.pop(context, value.trim()),
            decoration: InputDecoration(
              hintText: 'Name, or leave empty to use the title',
              prefixIcon: const Icon(LucideIcons.search, size: 18),
              suffixIcon: IconButton(
                icon: const Icon(LucideIcons.check, size: 18),
                onPressed: () => Navigator.pop(context, _controller.text.trim()),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 20),
            children: [
              if (query.isEmpty && options.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Text(
                    'Frequent',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: palette.muted),
                  ),
                ),
              for (final name in options)
                ListRow(
                  leading: CategoryIcon(
                    glyph: widget.type == 'deposit' ? LucideIcons.briefcase : LucideIcons.store,
                    color: 'slate',
                    size: 40,
                  ),
                  title: name,
                  onTap: () => Navigator.pop(context, name),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailsSheet extends ConsumerStatefulWidget {
  const _DetailsSheet({
    required this.type,
    required this.budget,
    required this.tags,
    required this.notes,
    required this.allowFee,
    required this.fee,
    required this.feeIncluded,
    required this.amount,
    required this.currency,
  });

  final String type;
  final String? budget;
  final String tags;
  final String notes;
  final bool allowFee;
  final String fee;
  final bool feeIncluded;
  final String amount;
  final String currency;

  @override
  ConsumerState<_DetailsSheet> createState() => _DetailsSheetState();
}

class _DetailsSheetState extends ConsumerState<_DetailsSheet> {
  late String? _budget = widget.budget;
  late final _tags = TextEditingController(text: widget.tags);
  late final _notes = TextEditingController(text: widget.notes);
  late final _fee = TextEditingController(text: widget.fee);
  late bool _feeIncluded = widget.feeIncluded;

  @override
  void dispose() {
    _fee.dispose();
    _tags.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final budgets = widget.type == 'withdrawal' ? ref.watch(budgetsProvider).value ?? const <Budget>[] : const <Budget>[];
    final amount = double.tryParse(widget.amount) ?? 0;
    final fee = double.tryParse(_fee.text.trim()) ?? 0;
    final feeFits = fee > 0 && amount > 0 && !(_feeIncluded && fee >= amount);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (budgets.isNotEmpty) ...[
            const FieldLabel('Budget'),
            QuickPicks(
              items: [for (final budget in budgets) (label: budget.name, hint: null, active: _budget == budget.id, leading: null)],
              onPick: (index) => setState(() => _budget = _budget == budgets[index].id ? null : budgets[index].id),
            ),
            const SizedBox(height: 16),
          ],
          if (widget.allowFee) ...[
            const FieldLabel('Fee'),
            TextField(
              controller: _fee,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: 'Bank or card charge, optional', suffixText: widget.currency),
            ),
            if (fee > 0) ...[
              const SizedBox(height: 10),
              Segmented<bool>(
                options: const {false: 'On top of the amount', true: 'Included in it'},
                value: _feeIncluded,
                onChanged: (included) => setState(() => _feeIncluded = included),
              ),
              const SizedBox(height: 8),
              Text(
                !feeFits
                    ? (_feeIncluded && fee >= amount && amount > 0 ? 'The fee must be less than the amount.' : 'Enter the amount first.')
                    : _feeIncluded
                    ? 'You are charged ${formatMoney('$amount', widget.currency)}. ${formatMoney('${amount - fee}', widget.currency)} goes through and ${formatMoney('$fee', widget.currency)} is saved as a fee.'
                    : 'You are charged ${formatMoney('${amount + fee}', widget.currency)}. ${formatMoney('$amount', widget.currency)} goes through and ${formatMoney('$fee', widget.currency)} is saved as a fee.',
                style: TextStyle(color: palette.muted, fontSize: 12.5, height: 1.4),
              ),
            ],
            const SizedBox(height: 16),
          ],
          const FieldLabel('Tags'),
          TextField(
            controller: _tags,
            decoration: const InputDecoration(hintText: 'Separate with commas', prefixIcon: Icon(LucideIcons.tag, size: 18)),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Notes'),
          TextField(
            controller: _notes,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(hintText: 'Anything worth remembering'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: widget.allowFee && fee > 0 && !feeFits
                ? null
                : () => Navigator.pop(context, (
                    budget: _budget,
                    tags: _tags.text.trim(),
                    notes: _notes.text.trim(),
                    fee: widget.allowFee && fee > 0 ? _fee.text.trim() : '',
                    feeIncluded: _feeIncluded,
                  )),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
