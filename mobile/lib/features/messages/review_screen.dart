import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/format.dart';
import '../../shared/text_values.dart';
import '../../shared/widgets.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';
import 'review_queue.dart';

const _ownAccounts = 'asset,liability';

/// Transactions found in bank messages, each waiting to be saved, corrected or dismissed.
class ReviewScreen extends ConsumerWidget {
  const ReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = ref.watch(reviewProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(LucideIcons.chevronLeft), tooltip: 'Back', onPressed: () => closeScreen(context)),
        title: const Text('To review'),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.clipboardPaste, size: 20),
            tooltip: 'Paste a message',
            onPressed: () => context.push('/capture'),
          ),
          IconButton(
            icon: const Icon(LucideIcons.settings2, size: 20),
            tooltip: 'Bank messages',
            onPressed: () => context.push('/messages'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.read(reviewProvider.notifier).collect(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            AsyncView(
              value: messages,
              builder: (messages) => messages.isEmpty
                  ? const EmptyState(
                      icon: LucideIcons.messageSquareText,
                      title: 'Nothing to review',
                      message: 'Transactions found in your bank messages wait here until you save them.',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final message in messages)
                          Padding(
                            key: ValueKey((message.receivedAt, message.text)),
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _MessageCard(message),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageCard extends ConsumerStatefulWidget {
  const _MessageCard(this.message);

  final DetectedMessage message;

  @override
  ConsumerState<_MessageCard> createState() => _MessageCardState();
}

class _MessageCardState extends ConsumerState<_MessageCard> {
  bool _saving = false;

  Future<void> _save(Account account) async {
    setState(() => _saving = true);
    try {
      final online = await ref
          .read(reviewProvider.notifier)
          .save(widget.message, ledgerId: ref.read(currentLedgerProvider).id, accountId: account.id);
      HapticFeedback.mediumImpact();
      if (mounted) showToast(context, online ? 'Saved' : 'Saved offline. It will sync when you are back online.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final message = widget.message;
    final parsed = message.parsed;
    final ledger = ref.watch(currentLedgerProvider);
    final accounts = ref.watch(accountsProvider(_ownAccounts)).value?.where((account) => account.active).toList() ?? const <Account>[];
    final account = message.accountIn(accounts, ledger.id, ref.watch(messageAccountsProvider).value ?? const {});
    final recent = ref.watch(transactionsProvider((query: '', type: null, accountId: null))).value?.items ?? const <Transaction>[];
    final duplicate = message.matchIn(recent);
    final ready = account != null && parsed.type != 'transfer' && !isForeign(parsed, account, ledger);
    final color = switch (parsed.type) {
      'withdrawal' => palette.negative,
      'deposit' => palette.positive,
      _ => palette.primary,
    };

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryIcon(
                glyph: switch (parsed.type) {
                  'withdrawal' => LucideIcons.arrowUpRight,
                  'deposit' => LucideIcons.arrowDownLeft,
                  _ => LucideIcons.arrowLeftRight,
                },
                color: switch (parsed.type) {
                  'withdrawal' => 'slate',
                  'deposit' => 'emerald',
                  _ => 'indigo',
                },
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      parsed.type == 'transfer' ? (parsed.incoming ? 'Cash added' : 'Cash withdrawn') : message.title,
                      style: text.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [formatDay(message.receivedAt), account?.name ?? message.sender].nonNulls.join(' · '),
                      style: text.bodySmall?.copyWith(color: palette.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                formatMoney(parsed.amount, parsed.currency ?? account?.currency?.code ?? ledger.currency.code),
                style: text.titleSmall?.copyWith(color: color),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            message.text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(color: palette.muted),
          ),
          if (duplicate != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(LucideIcons.copy, size: 14, color: palette.negative),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'May already be saved as "${duplicate.description}"',
                    style: text.bodySmall?.copyWith(color: palette.negative, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(foregroundColor: palette.muted),
                onPressed: _saving ? null : () => ref.read(reviewProvider.notifier).remove(message),
                child: const Text('Dismiss'),
              ),
              if (ledger.canEdit) ...[
                TextButton(
                  onPressed: _saving ? null : () => context.push('/new', extra: MessageDraft(message, account)),
                  child: Text(ready ? 'Edit' : 'Check and save'),
                ),
                if (ready) TextButton(onPressed: _saving ? null : () => _save(account), child: const Text('Save')),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Reads a message that was pasted here or shared from another app, then opens the add screen filled in.
class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key, this.text});

  final String? text;

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  late final _text = TextEditingController(text: widget.text);
  bool _reading = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (_text.text.trim().isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    _text.text = data?.text ?? '';
    await _read();
  }

  Future<void> _read() async {
    final text = _text.text.trim();
    final message = DetectedMessage.from(
      text: text,
      receivedAt: findDate(text, monthFirst: Platform.localeName.startsWith('en_US')) ?? DateTime.now(),
    );
    if (message == null) {
      setState(() => _problem = 'No completed payment found in this text.');
      return;
    }
    setState(() {
      _reading = true;
      _problem = null;
    });
    final ledger = ref.read(currentLedgerProvider);
    Account? account;
    try {
      final accounts = await ref.read(accountsProvider(_ownAccounts).future);
      account = message.accountIn(
        accounts.where((item) => item.active).toList(),
        ledger.id,
        await ref.read(messageAccountsProvider.future),
      );
    } on ApiException {
      // Offline: the add screen still works, with the account left at its default.
    }
    if (mounted) context.pushReplacement('/new', extra: MessageDraft(message, account));
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the accounts loaded while this screen is open.
    ref.watch(accountsProvider(_ownAccounts));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(LucideIcons.x, size: 22), tooltip: 'Close', onPressed: () => closeScreen(context)),
        title: const Text('Add from a message'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          TextField(
            controller: _text,
            minLines: 5,
            maxLines: 10,
            decoration: InputDecoration(hintText: 'Paste a bank or wallet message', errorText: _problem),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _reading ? null : _read, child: const Text('Read message')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _reading ? null : _paste,
            icon: const Icon(LucideIcons.clipboardPaste, size: 18),
            label: const Text('Paste from clipboard'),
          ),
        ],
      ),
    );
  }
}
