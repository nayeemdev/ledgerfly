import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/format.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';

/// Transactions linked to this one, such as a refund for a purchase, with a way to add and remove links.
class LinksSection extends ConsumerWidget {
  const LinksSection({super.key, required this.groupId, required this.canEdit});

  final String groupId;
  final bool canEdit;

  Future<void> _remove(BuildContext context, WidgetRef ref, TransactionLink link) async {
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.unlink,
      title: 'Remove this link?',
      message: 'Both transactions stay. Only the link between them goes.',
      confirm: 'Remove',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(apiProvider).delete(ledgerPath(ref.read(currentLedgerProvider), 'links/${link.id}'));
      ref.invalidate(transactionLinksProvider(groupId));
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final links = ref.watch(transactionLinksProvider(groupId)).value ?? const <TransactionLink>[];
    if (links.isEmpty && !canEdit) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text('Linked transactions', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
        if (links.isNotEmpty)
          SurfaceCard(
            child: Column(
              children: [
                for (final link in links)
                  ListRow(
                    leading: const CategoryIcon(glyph: LucideIcons.link, color: 'violet', size: 38),
                    title: link.title,
                    subtitle: '${link.label}${link.date == null ? '' : ' · ${formatDate(link.date!)}'}',
                    trailing: canEdit
                        ? IconButton(
                            tooltip: 'Remove link',
                            icon: Icon(LucideIcons.unlink, size: 18, color: palette.subtle),
                            onPressed: () => _remove(context, ref, link),
                          )
                        : null,
                    onTap: () => context.push('/transactions/${link.groupId}'),
                  ),
              ],
            ),
          ),
        if (canEdit)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => showAppSheet<bool>(
                context,
                title: 'Link a transaction',
                builder: (_) => _LinkForm(groupId: groupId),
              ),
              icon: const Icon(LucideIcons.link, size: 18),
              label: const Text('Link another transaction'),
            ),
          ),
      ],
    );
  }
}

class _LinkForm extends ConsumerStatefulWidget {
  const _LinkForm({required this.groupId});

  final String groupId;

  @override
  ConsumerState<_LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends ConsumerState<_LinkForm> {
  String _query = '';
  String? _typeId;
  bool _saving = false;

  Future<void> _link(LinkType type, Transaction other) async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).post(ledgerPath(ref.read(currentLedgerProvider), 'transactions/${widget.groupId}/links'), {
        'link_type_id': type.id,
        'group_id': other.groupId,
      });
      ref.invalidate(transactionLinksProvider(widget.groupId));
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
    final types = ref.watch(linkTypesProvider).value ?? const <LinkType>[];
    final type = types.where((item) => item.id == _typeId).firstOrNull ?? types.firstOrNull;
    final results = ref.watch(transactionsProvider((query: _query, type: null, accountId: null))).value?.items ?? const <Transaction>[];
    final candidates = results.where((item) => item.groupId != widget.groupId).take(30).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('This transaction...', style: TextStyle(color: palette.muted, fontSize: 13)),
              const SizedBox(height: 8),
              QuickPicks(
                items: [for (final item in types) (label: item.outward, hint: null, active: item.id == type?.id, leading: null)],
                onPick: (index) => setState(() => _typeId = types[index].id),
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: const InputDecoration(
                  hintText: 'Search for the other transaction',
                  prefixIcon: Icon(LucideIcons.search, size: 18),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 20),
            children: [
              for (final item in candidates)
                ListRow(
                  leading: const CategoryIcon(glyph: LucideIcons.receipt, color: 'slate', size: 38),
                  title: item.description,
                  subtitle: formatDate(item.date),
                  trailing: MoneyText(item.amount, item.currency.code, decimals: item.currency.decimals, tone: MoneyTone.none),
                  onTap: type == null || _saving ? null : () => _link(type, item),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
