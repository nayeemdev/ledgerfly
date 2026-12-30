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
import '../transactions/quick_add_screen.dart';
import 'ledger.dart';
import 'ledger_data.dart';

const _roles = {'owner': 'Owner', 'editor': 'Editor', 'viewer': 'Viewer'};
const _roleHints = {'owner': 'Manages the ledger and its members', 'editor': 'Records and changes transactions', 'viewer': 'Can only look'};

/// Creates a ledger and switches to it. Returns true when one was created.
Future<bool> showNewLedgerSheet(BuildContext context) async {
  final created = await showAppSheet<bool>(context, title: 'New ledger', builder: (_) => const _LedgerForm());
  return created == true;
}

class LedgerScreen extends ConsumerWidget {
  const LedgerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final ledger = ref.watch(currentLedgerProvider);
    final owner = ledger.role == 'owner';
    final me = ref.watch(userProvider).value?.id;
    final members = ref.watch(membersProvider);
    final invitations = ref.watch(invitationsProvider).value ?? const <Invitation>[];
    final accounts = ref.watch(accountsProvider('asset')).value ?? const <Account>[];
    String? nameOf(String? id) => accounts.where((account) => account.id == id).firstOrNull?.name;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ledger and members'),
        actions: [IconButton(tooltip: 'New ledger', icon: const Icon(LucideIcons.plus), onPressed: () => showNewLedgerSheet(context))],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          refreshLedgerData(ref.invalidate);
          ref.invalidate(membersProvider);
          await ref.read(membersProvider.future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            ListRow(
              leading: const CategoryIcon(glyph: LucideIcons.bookOpen, color: 'indigo', size: 44),
              title: ledger.name,
              subtitle:
                  '${ledger.currency.code} · ${_roles[ledger.role] ?? ledger.role} · Fiscal year starts ${_fiscal(ledger.fiscalYearStart)}',
              trailing: owner ? Icon(LucideIcons.pencil, size: 18, color: palette.subtle) : null,
              onTap: owner ? () => _edit(context, ledger) : null,
            ),
            const _Heading('Your defaults'),
            ListRow(
              leading: const CategoryIcon(glyph: LucideIcons.wallet, color: 'blue', size: 40),
              title: 'Default account',
              subtitle: nameOf(ledger.defaultAccountId) ?? 'Not set',
              trailing: Icon(LucideIcons.chevronRight, size: 18, color: palette.subtle),
              onTap: () => _pickDefault(
                context,
                ref,
                accounts,
                field: 'default_account_id',
                current: ledger.defaultAccountId,
                title: 'Default account',
              ),
            ),
            ListRow(
              leading: const CategoryIcon(glyph: LucideIcons.briefcase, color: 'emerald', size: 40),
              title: 'Default income account',
              subtitle: nameOf(ledger.defaultIncomeAccountId) ?? 'Same as default account',
              trailing: Icon(LucideIcons.chevronRight, size: 18, color: palette.subtle),
              onTap: () => _pickDefault(
                context,
                ref,
                accounts,
                field: 'default_income_account_id',
                current: ledger.defaultIncomeAccountId,
                title: 'Default income account',
              ),
            ),
            const _Heading('Members'),
            AsyncView(
              value: members,
              onRetry: () => ref.invalidate(membersProvider),
              builder: (members) => Column(
                children: [
                  for (final member in members)
                    ListRow(
                      leading: CategoryIcon(glyph: LucideIcons.user, color: member.id == me ? 'sky' : 'slate', size: 40),
                      title: member.id == me ? '${member.name} (you)' : member.name,
                      subtitle: '${member.email} · ${_roles[member.role] ?? member.role}',
                      trailing: (owner || member.id == me) ? Icon(LucideIcons.ellipsis, size: 18, color: palette.subtle) : null,
                      onTap: (owner || member.id == me) ? () => _memberActions(context, ref, member, isMe: member.id == me) : null,
                    ),
                ],
              ),
            ),
            if (owner) ...[
              const _Heading('Invitations'),
              ListRow(
                leading: const CategoryIcon(glyph: LucideIcons.userPlus, color: 'violet', size: 40),
                title: 'Invite someone',
                subtitle: 'They get an email with a link to join',
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: palette.subtle),
                onTap: () => showAppSheet<bool>(context, title: 'Invite someone', builder: (_) => const _InviteForm()),
              ),
              for (final invitation in invitations)
                ListRow(
                  leading: const CategoryIcon(glyph: LucideIcons.mail, color: 'amber', size: 40),
                  title: invitation.email,
                  subtitle:
                      '${_roles[invitation.role] ?? invitation.role}${invitation.expiresAt == null ? '' : ' · expires ${formatDate(invitation.expiresAt!)}'}',
                  trailing: Icon(LucideIcons.ellipsis, size: 18, color: palette.subtle),
                  onTap: () => _invitationActions(context, ref, invitation),
                ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.negative,
                    side: BorderSide(color: palette.negative.withValues(alpha: 0.5)),
                  ),
                  onPressed: () => _delete(context, ref, ledger),
                  child: const Text('Delete this ledger'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _fiscal(String monthDay) {
    final parts = monthDay.split('-');
    final month = int.tryParse(parts.first) ?? 1;
    final day = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
    const names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '$day ${names[(month - 1).clamp(0, 11)]}';
  }

  Future<void> _edit(BuildContext context, Ledger ledger) => showAppSheet<bool>(
    context,
    title: 'Edit ${ledger.name}',
    builder: (_) => _LedgerForm(ledger: ledger),
  );

  Future<void> _pickDefault(
    BuildContext context,
    WidgetRef ref,
    List<Account> accounts, {
    required String field,
    required String? current,
    required String title,
  }) async {
    final id = await pickAccount(context, accounts.where((account) => account.active).toList(), selected: current, title: title);
    if (id == null || !context.mounted) return;
    try {
      await ref.read(apiProvider).patch(ledgerPath(ref.read(currentLedgerProvider), 'membership'), {field: id});
      await _reloadLedgers(ref);
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _memberActions(BuildContext context, WidgetRef ref, Member member, {required bool isMe}) async {
    final owner = ref.read(currentLedgerProvider).role == 'owner';
    final choice = await showActionSheet<String>(
      context,
      title: member.name,
      actions: [
        if (owner) (icon: LucideIcons.shieldCheck, label: 'Change role', value: 'role', destructive: false),
        (
          icon: isMe ? LucideIcons.logOut : LucideIcons.userMinus,
          label: isMe ? 'Leave this ledger' : 'Remove from ledger',
          value: 'remove',
          destructive: true,
        ),
      ],
    );
    if (!context.mounted || choice == null) return;
    final ledger = ref.read(currentLedgerProvider);
    final api = ref.read(apiProvider);
    try {
      if (choice == 'role') {
        final role = await showAppSheet<String>(
          context,
          title: 'Role for ${member.name}',
          builder: (context) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 20),
            children: [
              for (final MapEntry(:key, :value) in _roles.entries)
                ListTile(
                  title: Text(value),
                  subtitle: Text(_roleHints[key]!),
                  trailing: key == member.role ? Icon(LucideIcons.circleCheck, size: 20, color: Palette.of(context).primary) : null,
                  onTap: () => Navigator.pop(context, key),
                ),
            ],
          ),
        );
        if (role == null || role == member.role) return;
        await api.patch(ledgerPath(ledger, 'members/${member.id}'), {'role': role});
        ref.invalidate(membersProvider);
        return;
      }
      final confirmed = await showConfirm(
        context,
        icon: isMe ? LucideIcons.logOut : LucideIcons.userMinus,
        title: isMe ? 'Leave ${ledger.name}?' : 'Remove ${member.name}?',
        message: 'They lose access to every account and transaction in this ledger.',
        confirm: isMe ? 'Leave' : 'Remove',
      );
      if (!confirmed) return;
      await api.delete(ledgerPath(ledger, 'members/${member.id}'));
      if (isMe) {
        await _leave(ref);
        if (context.mounted) closeScreen(context);
      } else {
        ref.invalidate(membersProvider);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _invitationActions(BuildContext context, WidgetRef ref, Invitation invitation) async {
    final choice = await showActionSheet<String>(
      context,
      title: invitation.email,
      actions: const [(icon: LucideIcons.mailX, label: 'Revoke invitation', value: 'revoke', destructive: true)],
    );
    if (choice == null || !context.mounted) return;
    try {
      await ref.read(apiProvider).delete(ledgerPath(ref.read(currentLedgerProvider), 'invitations/${invitation.id}'));
      ref.invalidate(invitationsProvider);
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Ledger ledger) async {
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.trash2,
      title: 'Delete ${ledger.name}?',
      message: 'Every account, transaction and attachment in this ledger is deleted for all members. This cannot be undone.',
      confirm: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(apiProvider).delete('ledgers/${ledger.id}');
      await _leave(ref);
      if (context.mounted) closeScreen(context);
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  /// Reloads the ledger list so the screen shows what the server now holds.
  static Future<void> _reloadLedgers(WidgetRef ref) async {
    ref.invalidate(ledgersProvider);
    await ref.read(ledgersProvider.future);
  }

  /// After leaving or deleting the current ledger, fall back to whichever ledger is left.
  static Future<void> _leave(WidgetRef ref) async {
    await ref.read(storageProvider).delete(key: 'ledger_id');
    await _reloadLedgers(ref);
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 6),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
  );
}

class _LedgerForm extends ConsumerStatefulWidget {
  const _LedgerForm({this.ledger});

  final Ledger? ledger;

  @override
  ConsumerState<_LedgerForm> createState() => _LedgerFormState();
}

class _LedgerFormState extends ConsumerState<_LedgerForm> {
  late final _name = TextEditingController(text: widget.ledger?.name);
  late final _fiscal = TextEditingController(text: widget.ledger?.fiscalYearStart ?? '01-01');
  late String? _currencyId = widget.ledger?.currency.id;
  bool _saving = false;

  bool get _editing => widget.ledger != null;

  @override
  void dispose() {
    _name.dispose();
    _fiscal.dispose();
    super.dispose();
  }

  bool get _fiscalValid => RegExp(r'^(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$').hasMatch(_fiscal.text.trim());

  Future<void> _save() async {
    final currencies = ref.read(currenciesProvider).value ?? const <Currency>[];
    final body = {
      'name': _name.text.trim(),
      'primary_currency_id': _currencyId ?? currencies.firstOrNull?.id,
      'fiscal_year_start': _fiscal.text.trim(),
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (_editing) {
        await api.patch('ledgers/${widget.ledger!.id}', body);
        ref.invalidate(ledgersProvider);
        await ref.read(ledgersProvider.future);
        refreshLedgerData(ref.invalidate);
      } else {
        final response = await api.post('ledgers', body);
        ref.invalidate(ledgersProvider);
        final ledgers = await ref.read(ledgersProvider.future);
        final created = ledgers.where((ledger) => ledger.id == (response['data'] as Json)['id']).firstOrNull;
        if (created != null) await ref.read(ledgerProvider.notifier).select(created);
      }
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
    final currencies = ref.watch(currenciesProvider).value ?? const <Currency>[];
    final selected = _currencyId ?? currencies.firstOrNull?.id;
    final ready = _name.text.trim().isNotEmpty && _fiscalValid && selected != null && !_saving;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Name', required: true),
          TextField(
            controller: _name,
            autofocus: !_editing,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Household, Business...'),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Primary currency', required: true),
          if (currencies.isEmpty)
            const LinearProgressIndicator()
          else
            QuickPicks(
              items: [
                for (final currency in currencies) (label: currency.code, hint: null, active: currency.id == selected, leading: null),
              ],
              onPick: (index) => setState(() => _currencyId = currencies[index].id),
            ),
          const SizedBox(height: 16),
          const FieldLabel('Fiscal year starts on', required: true),
          TextField(
            controller: _fiscal,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
              hintText: 'MM-DD',
              errorText: _fiscal.text.isNotEmpty && !_fiscalValid ? 'Use MM-DD, for example 07-01' : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Month and day, for example 07-01 for 1 July.', style: TextStyle(color: palette.muted, fontSize: 12.5)),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: ready ? _save : null, child: Text(_saving ? 'Saving...' : (_editing ? 'Save changes' : 'Create ledger'))),
        ],
      ),
    );
  }
}

class _InviteForm extends ConsumerStatefulWidget {
  const _InviteForm();

  @override
  ConsumerState<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends ConsumerState<_InviteForm> {
  final _email = TextEditingController();
  String _role = 'editor';
  bool _saving = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  bool get _valid => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());

  Future<void> _send() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).post(ledgerPath(ref.read(currentLedgerProvider), 'invitations'), {
        'email': _email.text.trim(),
        'role': _role,
      });
      ref.invalidate(invitationsProvider);
      if (mounted) {
        Navigator.pop(context, true);
        showToast(context, 'Invitation sent');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Email address', required: true),
          TextField(
            controller: _email,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'name@example.com'),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Role'),
          Segmented<String>(options: _roles, value: _role, onChanged: (role) => setState(() => _role = role)),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_roleHints[_role]!, style: TextStyle(color: palette.muted, fontSize: 12.5)),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _valid && !_saving ? _send : null, child: Text(_saving ? 'Sending...' : 'Send invite')),
        ],
      ),
    );
  }
}
