import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../shared/form_fields.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../categories/categories.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';

/// The transactions picked for a bulk change. Empty means the list is in its normal mode.
class SelectionNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => {};

  void toggle(String id) => state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};

  void clear() => state = {};
}

final selectedTransactionsProvider = NotifierProvider.autoDispose<SelectionNotifier, Set<String>>(SelectionNotifier.new);

enum _Bulk { setCategory, clearCategory, addTag, removeTag, setBudget, clearBudget, delete }

/// The bar shown while transactions are selected: change them together, or delete them.
class BulkBar extends ConsumerWidget {
  const BulkBar({super.key});

  Future<void> _apply(BuildContext context, WidgetRef ref, String action, [String? value]) async {
    final ids = ref.read(selectedTransactionsProvider).toList();
    try {
      final response = await ref.read(apiProvider).post(ledgerPath(ref.read(currentLedgerProvider), 'transactions/bulk'), {
        'transaction_ids': ids,
        'action': action,
        'value': value,
      });
      ref.read(selectedTransactionsProvider.notifier).clear();
      refreshLedgerData(ref.invalidate);
      final count = ((response as Json)['data'] as Json)['updated'];
      if (context.mounted) showToast(context, '$count ${count == 1 ? 'transaction' : 'transactions'} updated');
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<String?> _askText(BuildContext context, String title, String hint) => showAppSheet<String>(
    context,
    title: title,
    builder: (_) => _TextValueForm(hint: hint),
  );

  Future<void> _change(BuildContext context, WidgetRef ref) async {
    final choice = await showActionSheet<_Bulk>(
      context,
      title: 'Change ${ref.read(selectedTransactionsProvider).length} selected',
      actions: const [
        (icon: LucideIcons.layoutGrid, label: 'Set category', value: _Bulk.setCategory, destructive: false),
        (icon: LucideIcons.circleSlash, label: 'Clear category', value: _Bulk.clearCategory, destructive: false),
        (icon: LucideIcons.tag, label: 'Add a tag', value: _Bulk.addTag, destructive: false),
        (icon: LucideIcons.tags, label: 'Remove a tag', value: _Bulk.removeTag, destructive: false),
        (icon: LucideIcons.chartPie, label: 'Set budget', value: _Bulk.setBudget, destructive: false),
        (icon: LucideIcons.circleSlash, label: 'Clear budget', value: _Bulk.clearBudget, destructive: false),
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _Bulk.setCategory:
        final category = await pickCategory(context);
        if (category != null && context.mounted) await _apply(context, ref, 'set_category', category.name);
      case _Bulk.clearCategory:
        await _apply(context, ref, 'clear_category');
      case _Bulk.addTag:
        final tag = await _askText(context, 'Add a tag', 'Tag name');
        if (tag != null && context.mounted) await _apply(context, ref, 'add_tag', tag);
      case _Bulk.removeTag:
        final tag = await _askText(context, 'Remove a tag', 'Tag name');
        if (tag != null && context.mounted) await _apply(context, ref, 'remove_tag', tag);
      case _Bulk.setBudget:
        final budgets = ref.read(budgetsProvider).value ?? const <Budget>[];
        final index = await showActionSheet<int>(
          context,
          title: 'Set budget',
          actions: [
            for (var i = 0; i < budgets.length; i++) (icon: LucideIcons.chartPie, label: budgets[i].name, value: i, destructive: false),
          ],
        );
        if (index != null && context.mounted) await _apply(context, ref, 'set_budget', budgets[index].name);
      case _Bulk.clearBudget:
        await _apply(context, ref, 'clear_budget');
      case _Bulk.delete:
        break;
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final count = ref.read(selectedTransactionsProvider).length;
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.trash2,
      title: 'Delete $count ${count == 1 ? 'transaction' : 'transactions'}?',
      message: 'Split transactions are deleted as a whole. You can restore them from the web app.',
      confirm: 'Delete',
    );
    if (confirmed && context.mounted) await _apply(context, ref, 'delete_transaction');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(selectedTransactionsProvider).length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _change(context, ref),
                icon: const Icon(LucideIcons.pencil, size: 18),
                label: Text('Change $count'),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              tooltip: 'Delete',
              onPressed: () => _delete(context, ref),
              icon: const Icon(LucideIcons.trash2, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextValueForm extends StatefulWidget {
  const _TextValueForm({required this.hint});

  final String hint;

  @override
  State<_TextValueForm> createState() => _TextValueFormState();
}

class _TextValueFormState extends State<_TextValueForm> {
  final _value = TextEditingController();

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _value,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: widget.hint),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _value.text.trim().isEmpty ? null : () => Navigator.pop(context, _value.text.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }
}
