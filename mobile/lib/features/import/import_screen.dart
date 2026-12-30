import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/form_fields.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_data.dart';

const _fields = {
  'date': 'Date',
  'description': 'Description',
  'amount': 'Amount',
  'debit': 'Money out (debit)',
  'credit': 'Money in (credit)',
  'counterparty': 'Payee',
  'category': 'Category',
  'notes': 'Notes',
  'tags': 'Tags',
  'external_id': 'Reference',
};

const _dateFormats = {
  '': 'Detect it',
  'Y-m-d': '2026-12-31',
  'd/m/Y': '31/12/2026',
  'm/d/Y': '12/31/2026',
  'd.m.Y': '31.12.2026',
  'd-m-Y': '31-12-2026',
  'Y/m/d': '2026/12/31',
  'd/m/y': '31/12/26',
  'm/d/y': '12/31/26',
  'j M Y': '31 Dec 2026',
  'M j, Y': 'Dec 31, 2026',
  'Ymd': '20261231',
};

class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  Json? _job;
  List<List<String>> _sample = const [];
  final Map<String, int> _columns = {};
  String? _accountId;
  bool _hasHeader = true;
  String _dateFormat = '';
  String _decimal = '.';
  bool _negate = false;
  bool _skipDuplicates = true;
  bool _applyRules = true;
  bool _busy = false;

  bool get _csv => _job?['format'] == 'csv';

  Future<void> _pick() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['csv', 'tsv', 'txt', 'xml']);
    final path = file?.path;
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final response = await ref
          .read(apiProvider)
          .upload(ledgerPath(ref.read(currentLedgerProvider), 'imports'), filePath: path, fields: const {});
      final job = (response as Json)['data'] as Json;
      final suggested = (job['suggested_columns'] as Map? ?? const {}).map((key, value) => MapEntry(key as String, value as int));
      setState(() {
        _job = job;
        _sample = (job['sample'] as List? ?? const []).map((row) => (row as List).map((cell) => '$cell').toList()).toList();
        _columns
          ..clear()
          ..addAll(suggested);
      });
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _columnNames {
    final width = _sample.fold<int>(0, (most, row) => row.length > most ? row.length : most);
    final header = _hasHeader && _sample.isNotEmpty ? _sample.first : const <String>[];
    return [for (var i = 0; i < width; i++) header.length > i && header[i].trim().isNotEmpty ? header[i].trim() : 'Column ${i + 1}'];
  }

  String? get _problem {
    if (_accountId == null) return 'Choose the account these transactions belong to.';
    if (_csv &&
        (!_columns.containsKey('date') ||
            !(_columns.containsKey('amount') || _columns.containsKey('debit') || _columns.containsKey('credit')))) {
      return 'Choose at least the date and amount columns.';
    }
    return null;
  }

  Json get _config => {
    'account_id': _accountId,
    if (_csv) ...{
      'columns': _columns,
      'has_header': _hasHeader,
      'date_format': _dateFormat.isEmpty ? null : _dateFormat,
      'decimal_separator': _decimal,
      'negate': _negate,
    },
    'skip_duplicates': _skipDuplicates,
    'apply_rules': _applyRules,
  };

  Future<void> _preview() async {
    final problem = _problem;
    if (problem != null) return showToast(context, problem);
    setState(() => _busy = true);
    try {
      final response = await ref
          .read(apiProvider)
          .post(ledgerPath(ref.read(currentLedgerProvider), 'imports/${_job!['id']}/preview'), _config);
      if (!mounted) return;
      await showAppSheet<void>(
        context,
        title: 'Preview',
        builder: (_) => _PreviewSheet(response: response as Json),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run() async {
    final problem = _problem;
    if (problem != null) return showToast(context, problem);
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.fileUp,
      title: 'Import ${_job!['filename']}?',
      message: 'The transactions are added to your ledger. Rows that already exist are skipped when that is switched on.',
      confirm: 'Import',
      destructive: false,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final ledger = ref.read(currentLedgerProvider);
    final api = ref.read(apiProvider);
    try {
      await api.post(ledgerPath(ledger, 'imports/${_job!['id']}/run'), _config);
      Json job = _job!;
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        job = (await api.get(ledgerPath(ledger, 'imports/${_job!['id']}')) as Json)['data'] as Json;
        if (job['status'] == 'completed' || job['status'] == 'failed') break;
      }
      refreshLedgerData(ref.invalidate);
      if (!mounted) return;
      await showAppSheet<void>(
        context,
        title: 'Import ${job['status'] == 'completed' ? 'finished' : (job['status'] == 'failed' ? 'failed' : 'started')}',
        builder: (_) => _ResultSheet(job: job),
      );
      if (mounted) {
        setState(() => _job = null);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickColumn(String field) async {
    final names = _columnNames;
    final index = await showAppSheet<int>(
      context,
      title: _fields[field]!,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          ListTile(
            title: const Text('Not used'),
            trailing: _columns[field] == null ? const Icon(LucideIcons.circleCheck, size: 20) : null,
            onTap: () => Navigator.pop(context, -1),
          ),
          for (var i = 0; i < names.length; i++)
            ListTile(
              title: Text(names[i]),
              subtitle: _sample.length > (_hasHeader ? 1 : 0) && _sample[_hasHeader ? 1 : 0].length > i
                  ? Text(_sample[_hasHeader ? 1 : 0][i], maxLines: 1, overflow: TextOverflow.ellipsis)
                  : null,
              trailing: _columns[field] == i ? const Icon(LucideIcons.circleCheck, size: 20) : null,
              onTap: () => Navigator.pop(context, i),
            ),
        ],
      ),
    );
    if (index == null) return;
    setState(() => index < 0 ? _columns.remove(field) : _columns[field] = index);
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final canEdit = ref.watch(currentLedgerProvider).canEdit;
    final accounts = ref.watch(accountsProvider('asset,liability')).value?.where((account) => account.active).toList() ?? const <Account>[];
    final names = _columnNames;

    return Scaffold(
      appBar: AppBar(title: const Text('Import transactions')),
      body: !canEdit
          ? const EmptyState(
              icon: LucideIcons.lock,
              title: 'Editors only',
              message: 'Ask an owner to give you edit access to import transactions.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                if (_job == null) ...[
                  Text(
                    'Bring in a bank statement. Pick a CSV or TSV file, or a camt.053 XML statement, then check how its columns map before anything is added.',
                    style: TextStyle(color: palette.muted, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: _busy
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(LucideIcons.fileUp, size: 18),
                    label: Text(_busy ? 'Uploading...' : 'Choose a file'),
                  ),
                ] else ...[
                  Row(
                    children: [
                      const CategoryIcon(glyph: LucideIcons.fileText, color: 'sky', size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${_job!['filename']}',
                          style: Theme.of(context).textTheme.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(onPressed: _busy ? null : () => setState(() => _job = null), child: const Text('Change')),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const FieldLabel('Import into', required: true),
                  QuickPicks(
                    items: [
                      for (final account in accounts) (label: account.name, hint: null, active: account.id == _accountId, leading: null),
                    ],
                    onPick: (index) => setState(() => _accountId = accounts[index].id),
                  ),
                  if (_csv) ...[
                    const SizedBox(height: 16),
                    SwitchRow(label: 'First row is a header', value: _hasHeader, onChanged: (value) => setState(() => _hasHeader = value)),
                    const SizedBox(height: 20),
                    Text('Columns', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      'Tell LedgerFly which column holds what. Date and an amount are required.',
                      style: TextStyle(color: palette.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    for (final MapEntry(:key, :value) in _fields.entries)
                      ListRow(
                        leading: Icon(
                          _columns.containsKey(key) ? LucideIcons.circleCheck : LucideIcons.circle,
                          size: 22,
                          color: _columns.containsKey(key) ? palette.positive : palette.subtle,
                        ),
                        title: value,
                        subtitle: _columns[key] != null && _columns[key]! < names.length
                            ? names[_columns[key]!]
                            : (key == 'date' || key == 'amount' ? 'Required' : 'Not used'),
                        trailing: Icon(LucideIcons.chevronsUpDown, size: 16, color: palette.subtle),
                        onTap: () => _pickColumn(key),
                      ),
                    const SizedBox(height: 16),
                    const FieldLabel('Date format'),
                    QuickPicks(
                      items: [
                        for (final MapEntry(:key, :value) in _dateFormats.entries)
                          (label: value, hint: null, active: key == _dateFormat, leading: null),
                      ],
                      onPick: (index) => setState(() => _dateFormat = _dateFormats.keys.elementAt(index)),
                    ),
                    const SizedBox(height: 16),
                    const FieldLabel('Decimal separator'),
                    Segmented<String>(
                      options: const {'.': '1,234.56', ',': '1.234,56'},
                      value: _decimal,
                      onChanged: (value) => setState(() => _decimal = value),
                    ),
                    const SizedBox(height: 12),
                    SwitchRow(
                      label: 'Flip the signs',
                      hint: 'Use this if expenses show as positive amounts.',
                      value: _negate,
                      onChanged: (value) => setState(() => _negate = value),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SwitchRow(
                    label: 'Skip transactions already imported',
                    value: _skipDuplicates,
                    onChanged: (value) => setState(() => _skipDuplicates = value),
                  ),
                  const SizedBox(height: 12),
                  SwitchRow(label: 'Apply my rules to them', value: _applyRules, onChanged: (value) => setState(() => _applyRules = value)),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(onPressed: _busy ? null : _preview, child: const Text('Preview')),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(onPressed: _busy ? null : _run, child: Text(_busy ? 'Working...' : 'Import')),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class _PreviewSheet extends StatelessWidget {
  const _PreviewSheet({required this.response});

  final Json response;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final meta = response['meta'] as Json;
    final rows = (response['data'] as List).cast<Json>();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text(
            '${meta['total']} rows. ${meta['duplicates']} already imported. ${meta['invalid']} with problems.',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.muted),
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 20),
            children: [
              for (final row in rows.take(60))
                ListRow(
                  leading: Icon(
                    (row['errors'] as List).isNotEmpty
                        ? LucideIcons.circleAlert
                        : (row['duplicate'] == true ? LucideIcons.copy : LucideIcons.circleCheck),
                    size: 22,
                    color: (row['errors'] as List).isNotEmpty
                        ? palette.negative
                        : (row['duplicate'] == true ? palette.subtle : palette.positive),
                  ),
                  title: '${row['description'] ?? row['counterparty'] ?? 'Row ${row['line']}'}',
                  subtitle: (row['errors'] as List).isNotEmpty
                      ? (row['errors'] as List).join(', ')
                      : '${row['date']}${row['duplicate'] == true ? ' · already imported' : ''}',
                  trailing: Text('${row['amount']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResultSheet extends StatelessWidget {
  const _ResultSheet({required this.job});

  final Json job;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final stats = job['stats'] as Json?;
    final failures = (stats?['failures'] as List? ?? const []).cast<dynamic>();
    final text = switch (job['status']) {
      'completed' =>
        '${stats?['created'] ?? 0} added, ${stats?['duplicates'] ?? 0} duplicates skipped${(stats?['failed'] ?? 0) > 0 ? ', ${stats!['failed']} not imported' : ''}.',
      'failed' => job['error'] as String? ?? 'The import could not finish.',
      _ => 'It is still running. Check your transactions in a moment.',
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.muted, height: 1.4),
          ),
          if (failures.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final failure in failures.take(10)) Text('$failure', style: TextStyle(color: palette.negative, fontSize: 13)),
          ],
          const SizedBox(height: 20),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ],
      ),
    );
  }
}
