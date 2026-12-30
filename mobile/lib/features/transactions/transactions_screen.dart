import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';
import 'transaction_list.dart';
import 'transaction_selection.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const _types = {'': 'All', 'withdrawal': 'Expense', 'deposit': 'Income', 'transfer': 'Transfer'};

  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _type = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => setState(() => _query = value.trim()));
  }

  void _apply(String query) {
    _search.text = query;
    setState(() => _query = query.trim());
  }

  Future<void> _showSaved() async {
    final picked = await showAppSheet<String>(
      context,
      title: 'Saved searches',
      builder: (_) => _SavedSearches(current: _search.text.trim()),
    );
    if (picked != null) _apply(picked);
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(currentLedgerProvider).canEdit;
    final selection = ref.watch(selectedTransactionsProvider);
    final selecting = selection.isNotEmpty;
    final notifier = ref.read(selectedTransactionsProvider.notifier);

    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selecting) notifier.clear();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: selecting ? IconButton(tooltip: 'Cancel selection', icon: const Icon(LucideIcons.x), onPressed: notifier.clear) : null,
          title: Text(selecting ? '${selection.length} selected' : 'Transactions'),
        ),
        bottomNavigationBar: selecting && canEdit ? const BulkBar() : null,
        body: TransactionList(
          selectable: canEdit,
          filter: (query: _query, type: _type.isEmpty ? null : _type, accountId: null),
          header: [
            if (canEdit && !selecting)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  'Press and hold a transaction to select several.',
                  style: TextStyle(color: Palette.of(context).subtle, fontSize: 12.5),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: TextField(
                controller: _search,
                onChanged: _onSearch,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  hintText: 'Search, e.g. coffee or category:Groceries',
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_search.text.isNotEmpty)
                        IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(LucideIcons.x, size: 18),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                      IconButton(tooltip: 'Saved searches', icon: const Icon(LucideIcons.bookmark, size: 18), onPressed: _showSaved),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Segmented<String>(options: _types, value: _type, onChanged: (type) => setState(() => _type = type)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedSearches extends ConsumerStatefulWidget {
  const _SavedSearches({required this.current});

  final String current;

  @override
  ConsumerState<_SavedSearches> createState() => _SavedSearchesState();
}

class _SavedSearchesState extends ConsumerState<_SavedSearches> {
  final _name = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).post(ledgerPath(ref.read(currentLedgerProvider), 'saved-searches'), {
        'name': _name.text.trim(),
        'query': widget.current,
      });
      ref.invalidate(savedSearchesProvider);
      _name.clear();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(SavedSearch search) async {
    try {
      await ref.read(apiProvider).delete(ledgerPath(ref.read(currentLedgerProvider), 'saved-searches/${search.id}'));
      ref.invalidate(savedSearchesProvider);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final searches = ref.watch(savedSearchesProvider);
    final canSave = widget.current.isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canSave)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(hintText: 'Name for "${widget.current}"'),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(onPressed: _name.text.trim().isEmpty || _saving ? null : _save, child: const Text('Save')),
              ],
            ),
          ),
        Flexible(
          child: AsyncView(
            value: searches,
            onRetry: () => ref.invalidate(savedSearchesProvider),
            builder: (searches) => searches.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    child: Text(
                      canSave ? 'Name this search above to keep it.' : 'Type a search first, then save it here to use it again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: palette.muted),
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 20),
                    children: [
                      for (final search in searches)
                        ListRow(
                          leading: const CategoryIcon(glyph: LucideIcons.bookmark, color: 'amber', size: 38),
                          title: search.name,
                          subtitle: search.query,
                          trailing: IconButton(
                            tooltip: 'Delete',
                            icon: Icon(LucideIcons.trash2, size: 18, color: palette.subtle),
                            onPressed: () => _delete(search),
                          ),
                          onTap: () => Navigator.pop(context, search.query),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
