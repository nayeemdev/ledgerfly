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

class TagsScreen extends ConsumerWidget {
  const TagsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = ref.watch(tagsProvider);
    final canEdit = ref.watch(currentLedgerProvider).canEdit;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tags'),
        actions: [if (canEdit) IconButton(tooltip: 'New tag', icon: const Icon(LucideIcons.plus), onPressed: () => showTagSheet(context))],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(tagsProvider.future),
        child: AsyncView(
          value: tags,
          onRetry: () => ref.invalidate(tagsProvider),
          builder: (tags) => tags.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    EmptyState(
                      icon: LucideIcons.tag,
                      title: 'No tags yet',
                      message: 'Tags group transactions across categories, such as a trip or a project.',
                    ),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    for (final tag in tags)
                      ListRow(
                        leading: const CategoryIcon(glyph: LucideIcons.tag, color: 'violet'),
                        title: tag.name,
                        subtitle: [
                          if (tag.count != null) '${tag.count} transactions',
                          if (tag.date != null) formatDate(tag.date!),
                        ].join(' · '),
                        trailing: canEdit ? Icon(LucideIcons.pencil, size: 16, color: Palette.of(context).subtle) : null,
                        onTap: canEdit ? () => showTagSheet(context, tag: tag) : null,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

Future<bool> showTagSheet(BuildContext context, {Tag? tag}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: tag == null ? 'New tag' : 'Edit tag',
    builder: (_) => _TagForm(tag: tag),
  );
  return saved == true;
}

class _TagForm extends ConsumerStatefulWidget {
  const _TagForm({this.tag});

  final Tag? tag;

  @override
  ConsumerState<_TagForm> createState() => _TagFormState();
}

class _TagFormState extends ConsumerState<_TagForm> {
  late final _name = TextEditingController(text: widget.tag?.name);
  late final _description = TextEditingController(text: widget.tag?.description);
  late DateTime? _date = widget.tag?.date;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final body = {
      'name': _name.text.trim(),
      'description': _description.text.trim().isEmpty ? null : _description.text.trim(),
      'date': _date == null ? null : isoDate(_date!),
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (widget.tag == null) {
        await api.post(ledgerPath(ledger, 'tags'), body);
      } else {
        await api.patch(ledgerPath(ledger, 'tags/${widget.tag!.id}'), body);
      }
      refreshLedgerData(ref.invalidate);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final tag = widget.tag!;
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.trash2,
      title: 'Delete ${tag.name}?',
      message: 'It is removed from every transaction that uses it.',
      confirm: 'Delete',
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).delete(ledgerPath(ref.read(currentLedgerProvider), 'tags/${tag.id}'));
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
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Name', required: true),
          TextField(
            controller: _name,
            autofocus: widget.tag == null,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Holiday, Project X...'),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Description'),
          TextField(controller: _description, maxLines: 3, minLines: 2, textCapitalization: TextCapitalization.sentences),
          const SizedBox(height: 16),
          const FieldLabel('Date'),
          DateField(value: _date, onChanged: (date) => setState(() => _date = date)),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _name.text.trim().isEmpty || _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : (widget.tag == null ? 'Create tag' : 'Save changes')),
          ),
          if (widget.tag != null)
            TextButton(
              onPressed: _saving ? null : _delete,
              child: Text('Delete tag', style: TextStyle(color: palette.negative)),
            ),
        ],
      ),
    );
  }
}
