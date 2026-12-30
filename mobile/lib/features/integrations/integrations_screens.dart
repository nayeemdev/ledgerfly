import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class ExchangeRatesScreen extends ConsumerWidget {
  const ExchangeRatesScreen({super.key});

  Future<void> _fetch(BuildContext context, WidgetRef ref) async {
    try {
      final response = await ref.read(apiProvider).post(ledgerPath(ref.read(currentLedgerProvider), 'exchange-rates/fetch'));
      ref.invalidate(exchangeRatesProvider);
      final count = ((response as Json)['data'] as Json)['fetched'];
      if (context.mounted) showToast(context, '$count rates updated');
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final ledger = ref.watch(currentLedgerProvider);
    final rates = ref.watch(exchangeRatesProvider);
    final canEdit = ledger.canEdit;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Exchange rates'),
        actions: [
          if (canEdit) ...[
            IconButton(tooltip: 'Fetch now', icon: const Icon(LucideIcons.refreshCw, size: 20), onPressed: () => _fetch(context, ref)),
            IconButton(
              tooltip: 'Add a rate',
              icon: const Icon(LucideIcons.plus),
              onPressed: () => showAppSheet<bool>(context, title: 'Add a rate', builder: (_) => const _RateForm()),
            ),
          ],
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(exchangeRatesProvider.future),
        child: AsyncView(
          value: rates,
          onRetry: () => ref.invalidate(exchangeRatesProvider),
          builder: (rates) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Rates for ${ledger.currency.code} are fetched every day. Rates you add here win over fetched ones for this ledger.',
                  style: TextStyle(color: palette.muted, fontSize: 13.5),
                ),
              ),
              if (rates.isEmpty)
                const EmptyState(icon: LucideIcons.arrowLeftRight, title: 'No rates yet', message: 'Fetch them now or add one by hand.')
              else
                for (final rate in rates)
                  ListRow(
                    leading: CategoryIcon(glyph: LucideIcons.arrowLeftRight, color: rate.manual ? 'amber' : 'slate', size: 40),
                    title: '1 ${rate.from} = ${rate.rate} ${rate.to}',
                    subtitle: '${formatDate(rate.date)}${rate.manual ? ' · Added by hand' : ''}',
                    trailing: canEdit && rate.manual ? Icon(LucideIcons.trash2, size: 18, color: palette.subtle) : null,
                    onTap: canEdit && rate.manual ? () => _delete(context, ref, rate) : null,
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, ExchangeRate rate) async {
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.trash2,
      title: 'Delete this rate?',
      message: '1 ${rate.from} = ${rate.rate} ${rate.to} on ${formatDate(rate.date)}.',
      confirm: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(apiProvider).delete(ledgerPath(ref.read(currentLedgerProvider), 'exchange-rates/${rate.id}'));
      ref.invalidate(exchangeRatesProvider);
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }
}

class _RateForm extends ConsumerStatefulWidget {
  const _RateForm();

  @override
  ConsumerState<_RateForm> createState() => _RateFormState();
}

class _RateFormState extends ConsumerState<_RateForm> {
  final _rate = TextEditingController();
  String? _fromId;
  String? _toId;
  DateTime _date = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).post(ledgerPath(ledger, 'exchange-rates'), {
        'from_currency_id': _fromId,
        'to_currency_id': _toId ?? ledger.currency.id,
        'date': isoDate(_date),
        'rate': _rate.text.trim(),
      });
      ref.invalidate(exchangeRatesProvider);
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
    final toId = _toId ?? ledger.currency.id;
    final ready = _fromId != null && _fromId != toId && (double.tryParse(_rate.text.trim()) ?? 0) > 0 && !_saving;

    Widget picker(String label, String? selected, ValueChanged<String> onPick) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(label, required: true),
          QuickPicks(
            items: [for (final currency in currencies) (label: currency.code, hint: null, active: currency.id == selected, leading: null)],
            onPick: (index) => onPick(currencies[index].id),
          ),
        ],
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          picker('1 unit of', _fromId, (id) => setState(() => _fromId = id)),
          picker('equals, in', toId, (id) => setState(() => _toId = id)),
          const FieldLabel('Rate', required: true),
          TextField(
            controller: _rate,
            keyboardType: decimalKeyboard,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: '0.00'),
          ),
          const SizedBox(height: 16),
          const FieldLabel('On'),
          DateField(value: _date, last: DateTime.now(), onChanged: (date) => setState(() => _date = date ?? _date)),
          const SizedBox(height: 24),
          FilledButton(onPressed: ready ? _save : null, child: Text(_saving ? 'Adding...' : 'Add rate')),
        ],
      ),
    );
  }
}

const _webhookEvents = {
  'transaction.created': 'Transaction created',
  'transaction.updated': 'Transaction updated',
  'transaction.deleted': 'Transaction deleted',
};

class WebhooksScreen extends ConsumerWidget {
  const WebhooksScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final secret = await showAppSheet<String>(context, title: 'New webhook', builder: (_) => const _WebhookForm());
    if (secret == null || !context.mounted) return;
    await showAppSheet<void>(
      context,
      title: 'Signing secret',
      builder: (_) => _SecretReveal(secret: secret),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, Webhook webhook) async {
    final choice = await showActionSheet<String>(
      context,
      title: webhook.title,
      actions: [
        (icon: LucideIcons.pencil, label: 'Edit', value: 'edit', destructive: false),
        (
          icon: webhook.active ? LucideIcons.pause : LucideIcons.play,
          label: webhook.active ? 'Pause' : 'Resume',
          value: 'toggle',
          destructive: false,
        ),
        (icon: LucideIcons.keyRound, label: 'Show signing secret', value: 'secret', destructive: false),
        (icon: LucideIcons.trash2, label: 'Delete', value: 'delete', destructive: true),
      ],
    );
    if (!context.mounted || choice == null) return;
    final ledger = ref.read(currentLedgerProvider);
    final api = ref.read(apiProvider);
    try {
      switch (choice) {
        case 'edit':
          await showAppSheet<String>(
            context,
            title: 'Edit ${webhook.title}',
            builder: (_) => _WebhookForm(webhook: webhook),
          );
        case 'toggle':
          await api.patch(ledgerPath(ledger, 'webhooks/${webhook.id}'), {'active': !webhook.active});
          ref.invalidate(webhooksProvider);
        case 'secret':
          final response = await api.post(ledgerPath(ledger, 'webhooks/${webhook.id}/secret'));
          final secret = ((response as Json)['data'] as Json)['secret'] as String;
          if (context.mounted) {
            await showAppSheet<void>(context, title: 'Signing secret', builder: (_) => _SecretReveal(secret: secret));
          }
        default:
          final confirmed = await showConfirm(
            context,
            icon: LucideIcons.trash2,
            title: 'Delete ${webhook.title}?',
            message: 'No more events are sent to this address.',
            confirm: 'Delete',
          );
          if (!confirmed) return;
          await api.delete(ledgerPath(ledger, 'webhooks/${webhook.id}'));
          ref.invalidate(webhooksProvider);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final owner = ref.watch(currentLedgerProvider).role == 'owner';
    final webhooks = ref.watch(webhooksProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Webhooks'),
        actions: [
          if (owner) IconButton(tooltip: 'New webhook', icon: const Icon(LucideIcons.plus), onPressed: () => _create(context, ref)),
        ],
      ),
      body: !owner
          ? const EmptyState(icon: LucideIcons.lock, title: 'Owners only', message: 'Only owners can manage webhooks.')
          : RefreshIndicator.adaptive(
              onRefresh: () => ref.refresh(webhooksProvider.future),
              child: AsyncView(
                value: webhooks,
                onRetry: () => ref.invalidate(webhooksProvider),
                builder: (webhooks) => ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Text(
                        'Send transaction events to another service. Each request is signed with the X-LedgerFly-Signature header.',
                        style: TextStyle(color: palette.muted, fontSize: 13.5),
                      ),
                    ),
                    if (webhooks.isEmpty)
                      const EmptyState(icon: LucideIcons.webhook, title: 'No webhooks yet', message: 'Tap the + button to add one.')
                    else
                      for (final webhook in webhooks)
                        ListRow(
                          leading: CategoryIcon(glyph: LucideIcons.webhook, color: webhook.active ? 'indigo' : 'slate', size: 40),
                          title: webhook.active ? webhook.title : '${webhook.title} (paused)',
                          subtitle: webhook.url,
                          trailing: Icon(LucideIcons.ellipsis, size: 18, color: palette.subtle),
                          onTap: () => _menu(context, ref, webhook),
                        ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _WebhookForm extends ConsumerStatefulWidget {
  const _WebhookForm({this.webhook});

  final Webhook? webhook;

  @override
  ConsumerState<_WebhookForm> createState() => _WebhookFormState();
}

class _WebhookFormState extends ConsumerState<_WebhookForm> {
  late final _title = TextEditingController(text: widget.webhook?.title);
  late final _url = TextEditingController(text: widget.webhook?.url);
  late final Set<String> _events = {...(widget.webhook?.events ?? _webhookEvents.keys)};
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    super.dispose();
  }

  bool get _urlValid => Uri.tryParse(_url.text.trim())?.hasAuthority == true && RegExp(r'^https?://').hasMatch(_url.text.trim());

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final body = {'title': _title.text.trim(), 'url': _url.text.trim(), 'events': _events.toList()};
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (widget.webhook == null) {
        final response = await api.post(ledgerPath(ledger, 'webhooks'), body);
        ref.invalidate(webhooksProvider);
        if (mounted) Navigator.pop(context, ((response as Json)['data'] as Json)['secret'] as String);
      } else {
        await api.patch(ledgerPath(ledger, 'webhooks/${widget.webhook!.id}'), body);
        ref.invalidate(webhooksProvider);
        if (mounted) Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _title.text.trim().isNotEmpty && _urlValid && _events.isNotEmpty && !_saving;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Name', required: true),
          TextField(
            controller: _title,
            autofocus: widget.webhook == null,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Zapier, Home server...'),
          ),
          const SizedBox(height: 16),
          const FieldLabel('URL', required: true),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'https://example.com/hook',
              errorText: _url.text.isNotEmpty && !_urlValid ? 'Enter a full http or https address' : null,
            ),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Events', required: true),
          for (final MapEntry(:key, :value) in _webhookEvents.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SwitchRow(
                label: value,
                hint: key,
                value: _events.contains(key),
                onChanged: (on) => setState(() => on ? _events.add(key) : _events.remove(key)),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: ready ? _save : null,
            child: Text(_saving ? 'Saving...' : (widget.webhook == null ? 'Create webhook' : 'Save changes')),
          ),
        ],
      ),
    );
  }
}

class _SecretReveal extends StatelessWidget {
  const _SecretReveal({required this.secret});

  final String secret;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Use this to check the X-LedgerFly-Signature on each request. Keep it private.',
            style: TextStyle(color: palette.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(14)),
            child: SelectableText(secret, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(LucideIcons.copy, size: 18),
            label: const Text('Copy secret'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: secret));
              if (context.mounted) showToast(context, 'Secret copied');
            },
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ],
      ),
    );
  }
}
