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

const triggerNames = {
  'description_is': 'Description is',
  'description_contains': 'Description contains',
  'description_starts': 'Description starts with',
  'description_ends': 'Description ends with',
  'amount_is': 'Amount is',
  'amount_more': 'Amount is more than',
  'amount_less': 'Amount is less than',
  'source_account_is': 'Source account is',
  'source_account_contains': 'Source account contains',
  'destination_account_is': 'Destination account is',
  'destination_account_contains': 'Destination account contains',
  'category_is': 'Category is',
  'budget_is': 'Budget is',
  'bill_is': 'Bill is',
  'tag_is': 'Has tag',
  'has_any_tag': 'Has any tag',
  'has_no_category': 'Has no category',
  'has_no_budget': 'Has no budget',
  'notes_contain': 'Notes contain',
  'currency_is': 'Currency is',
  'transaction_type': 'Type is (withdrawal, deposit, transfer)',
  'date_before': 'Date is before',
  'date_after': 'Date is after',
};

const actionNames = {
  'set_category': 'Set category to',
  'clear_category': 'Clear category',
  'set_budget': 'Set budget to',
  'clear_budget': 'Clear budget',
  'link_to_bill': 'Link to bill',
  'add_tag': 'Add tag',
  'remove_tag': 'Remove tag',
  'remove_all_tags': 'Remove all tags',
  'set_description': 'Set description to',
  'prepend_description': 'Put text before description',
  'append_description': 'Put text after description',
  'set_notes': 'Set notes to',
  'append_notes': 'Add to notes',
  'clear_notes': 'Clear notes',
  'set_destination_account': 'Set payee (expense account) to',
  'set_source_account': 'Set payer (revenue account) to',
  'delete_transaction': 'Delete the transaction',
  'notify': 'Notify ledger members',
};

const _runsOn = {'both': 'Added or changed', 'store': 'Added', 'update': 'Changed'};

String _quoted(String label, String? value) => value == null || value.isEmpty ? label : '$label "$value"';

String ruleSummary(Rule rule) {
  final when = rule.triggers
      .map((trigger) => '${trigger.negated ? 'Not: ' : ''}${_quoted(triggerNames[trigger.type] ?? trigger.type, trigger.value)}')
      .join(rule.strict ? ' and ' : ' or ');
  final then = rule.actions.map((action) => _quoted(actionNames[action.type] ?? action.type, action.value)).join(', ');
  return 'When $when, then $then';
}

class RulesScreen extends ConsumerWidget {
  const RulesScreen({super.key});

  Future<void> _newGroup(BuildContext context, WidgetRef ref, {required bool first}) async {
    final title = await showAppSheet<String>(context, title: 'New group', builder: (_) => const _GroupTitleForm());
    if (title == null || !context.mounted) return;
    try {
      final groups = ref.read(ruleGroupsProvider).value ?? const <RuleGroup>[];
      final response = await ref.read(apiProvider).post(ledgerPath(ref.read(currentLedgerProvider), 'rule-groups'), {
        'title': title,
        'order': groups.length,
      });
      refreshLedgerData(ref.invalidate);
      if (first && context.mounted) {
        await showRuleSheet(
          context,
          groups: [...groups, RuleGroup.fromJson((response as Json)['data'] as Json)],
          groupId: (response['data'] as Json)['id'] as String,
        );
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(ruleGroupsProvider);
    final canEdit = ref.watch(currentLedgerProvider).canEdit;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rules'),
        actions: [
          if (canEdit)
            IconButton(tooltip: 'New group', icon: const Icon(LucideIcons.plus), onPressed: () => _newGroup(context, ref, first: false)),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(ruleGroupsProvider.future),
        child: AsyncView(
          value: groups,
          onRetry: () => ref.invalidate(ruleGroupsProvider),
          builder: (groups) => groups.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const EmptyState(
                      icon: LucideIcons.wandSparkles,
                      title: 'No rules yet',
                      message: 'For example: when the description contains "Uber", set the category to Transport.',
                    ),
                    if (canEdit)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: FilledButton(
                          onPressed: () => _newGroup(context, ref, first: true),
                          child: const Text('Create your first rule'),
                        ),
                      ),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [for (final group in groups) _GroupSection(group: group, groups: groups, canEdit: canEdit)],
                ),
        ),
      ),
    );
  }
}

class _GroupSection extends ConsumerWidget {
  const _GroupSection({required this.group, required this.groups, required this.canEdit});

  final RuleGroup group;
  final List<RuleGroup> groups;
  final bool canEdit;

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final choice = await showActionSheet<String>(
      context,
      title: group.title,
      actions: [
        (icon: LucideIcons.plus, label: 'Add a rule', value: 'add', destructive: false),
        (
          icon: group.active ? LucideIcons.pause : LucideIcons.play,
          label: group.active ? 'Pause group' : 'Resume group',
          value: 'toggle',
          destructive: false,
        ),
        (icon: LucideIcons.trash2, label: 'Delete group and its rules', value: 'delete', destructive: true),
      ],
    );
    if (!context.mounted || choice == null) return;
    final ledger = ref.read(currentLedgerProvider);
    try {
      switch (choice) {
        case 'add':
          await showRuleSheet(context, groups: groups, groupId: group.id);
        case 'toggle':
          await ref.read(apiProvider).patch(ledgerPath(ledger, 'rule-groups/${group.id}'), {'active': !group.active});
          refreshLedgerData(ref.invalidate);
        default:
          final confirmed = await showConfirm(
            context,
            icon: LucideIcons.trash2,
            title: 'Delete ${group.title}?',
            message: 'Every rule in this group is deleted too.',
            confirm: 'Delete',
          );
          if (!confirmed) return;
          await ref.read(apiProvider).delete(ledgerPath(ledger, 'rule-groups/${group.id}'));
          refreshLedgerData(ref.invalidate);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  group.active ? group.title : '${group.title} (paused)',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700, color: group.active ? null : palette.muted),
                ),
              ),
              if (canEdit)
                IconButton(
                  tooltip: 'Group actions',
                  icon: const Icon(LucideIcons.ellipsis, size: 20),
                  onPressed: () => _menu(context, ref),
                ),
            ],
          ),
        ),
        if (group.rules.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('No rules in this group.', style: TextStyle(color: palette.muted, fontSize: 13.5)),
          )
        else
          for (final rule in group.rules) _RuleTile(rule: rule, groups: groups, canEdit: canEdit),
      ],
    );
  }
}

class _RuleTile extends ConsumerWidget {
  const _RuleTile({required this.rule, required this.groups, required this.canEdit});

  final Rule rule;
  final List<RuleGroup> groups;
  final bool canEdit;

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final choice = await showActionSheet<String>(
      context,
      title: rule.title,
      actions: [
        (icon: LucideIcons.flaskConical, label: 'See what it would match', value: 'test', destructive: false),
        if (canEdit) (icon: LucideIcons.play, label: 'Apply to existing transactions', value: 'apply', destructive: false),
        if (canEdit) (icon: LucideIcons.pencil, label: 'Edit', value: 'edit', destructive: false),
        if (canEdit) (icon: LucideIcons.trash2, label: 'Delete', value: 'delete', destructive: true),
      ],
    );
    if (!context.mounted || choice == null) return;
    final ledger = ref.read(currentLedgerProvider);
    final api = ref.read(apiProvider);
    try {
      switch (choice) {
        case 'test':
          final response = await api.post(ledgerPath(ledger, 'rules/${rule.id}/test'));
          final matches = ((response as Json)['data'] as List).map((json) => Transaction.fromJson(json as Json)).toList();
          if (context.mounted) await _showMatches(context, matches);
        case 'apply':
          final confirmed = await showConfirm(
            context,
            icon: LucideIcons.play,
            title: 'Apply ${rule.title}?',
            message: 'It runs on every existing transaction it matches and changes them.',
            confirm: 'Apply',
            destructive: false,
          );
          if (!confirmed) return;
          final response = await api.post(ledgerPath(ledger, 'rules/${rule.id}/apply'));
          refreshLedgerData(ref.invalidate);
          final applied = ((response as Json)['data'] as Json)['applied'];
          if (context.mounted) showToast(context, 'Applied to $applied transactions');
        case 'edit':
          await showRuleSheet(context, groups: groups, groupId: rule.groupId, rule: rule);
        default:
          final confirmed = await showConfirm(
            context,
            icon: LucideIcons.trash2,
            title: 'Delete ${rule.title}?',
            message: 'Transactions it already changed stay as they are.',
            confirm: 'Delete',
          );
          if (!confirmed) return;
          await api.delete(ledgerPath(ledger, 'rules/${rule.id}'));
          refreshLedgerData(ref.invalidate);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _showMatches(BuildContext context, List<Transaction> matches) {
    return showAppSheet<void>(
      context,
      title: matches.isEmpty ? 'No matches' : '${matches.length} ${matches.length == 1 ? 'transaction matches' : 'transactions match'}',
      builder: (context) => matches.isEmpty
          ? const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 32),
              child: Text('No existing transaction matches this rule yet.', textAlign: TextAlign.center),
            )
          : ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                for (final match in matches.take(50))
                  ListRow(
                    leading: const CategoryIcon(glyph: LucideIcons.receipt, color: 'slate', size: 38),
                    title: match.description,
                    subtitle: formatDate(match.date),
                    trailing: MoneyText(match.amount, match.currency.code, decimals: match.currency.decimals, tone: MoneyTone.none),
                  ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    return ListRow(
      onTap: () => _menu(context, ref),
      leading: CategoryIcon(glyph: LucideIcons.wandSparkles, color: rule.active ? 'violet' : 'slate'),
      title: rule.title,
      subtitle: ruleSummary(rule),
      trailing: canEdit
          ? Switch.adaptive(
              value: rule.active,
              activeTrackColor: palette.primary,
              onChanged: (value) async {
                try {
                  await ref.read(apiProvider).put(ledgerPath(ref.read(currentLedgerProvider), 'rules/${rule.id}'), {'active': value});
                  refreshLedgerData(ref.invalidate);
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
            )
          : null,
    );
  }
}

class _GroupTitleForm extends StatefulWidget {
  const _GroupTitleForm();

  @override
  State<_GroupTitleForm> createState() => _GroupTitleFormState();
}

class _GroupTitleFormState extends State<_GroupTitleForm> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Name', required: true),
          TextField(
            controller: _title,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'My rules, Shopping...'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _title.text.trim().isEmpty ? null : () => Navigator.pop(context, _title.text.trim()),
            child: const Text('Create group'),
          ),
        ],
      ),
    );
  }
}

Future<bool> showRuleSheet(BuildContext context, {required List<RuleGroup> groups, required String groupId, Rule? rule}) async {
  final saved = await showAppSheet<bool>(
    context,
    title: rule == null ? 'New rule' : 'Edit ${rule.title}',
    builder: (_) => _RuleForm(groups: groups, groupId: groupId, rule: rule),
  );
  return saved == true;
}

class _RuleForm extends ConsumerStatefulWidget {
  const _RuleForm({required this.groups, required this.groupId, this.rule});

  final List<RuleGroup> groups;
  final String groupId;
  final Rule? rule;

  @override
  ConsumerState<_RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends ConsumerState<_RuleForm> {
  late final _title = TextEditingController(text: widget.rule?.title);
  late String _groupId = widget.groupId;
  late String _triggerOn = widget.rule?.triggerOn ?? 'both';
  late bool _strict = widget.rule?.strict ?? true;
  late bool _stop = widget.rule?.stopProcessing ?? false;
  late bool _active = widget.rule?.active ?? true;
  late List<RuleTrigger> _triggers = widget.rule?.triggers ?? [const RuleTrigger(type: 'description_contains', value: '')];
  late List<RuleAction> _actions = widget.rule?.actions ?? [const RuleAction(type: 'set_category', value: '')];
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool _needsValue(String kind, String type) => ref.read(ruleOptionsProvider).value?['$kind:$type'] ?? true;

  Future<String?> _pickType(String title, Map<String, String> names, String selected) => showAppSheet<String>(
    context,
    title: title,
    builder: (context) {
      final palette = Palette.of(context);
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          for (final MapEntry(:key, :value) in names.entries)
            ListTile(
              title: Text(value),
              trailing: key == selected ? Icon(LucideIcons.circleCheck, size: 20, color: palette.primary) : null,
              onTap: () => Navigator.pop(context, key),
            ),
        ],
      );
    },
  );

  bool get _ready {
    final triggersOk = _triggers.every((trigger) => !_needsValue('triggers', trigger.type) || (trigger.value ?? '').trim().isNotEmpty);
    final actionsOk = _actions.every((action) => !_needsValue('actions', action.type) || (action.value ?? '').trim().isNotEmpty);
    return _title.text.trim().isNotEmpty && triggersOk && actionsOk && !_saving;
  }

  Future<void> _save() async {
    final ledger = ref.read(currentLedgerProvider);
    final body = {
      'title': _title.text.trim(),
      'rule_group_id': _groupId,
      'trigger_on': _triggerOn,
      'strict': _strict,
      'stop_processing': _stop,
      'active': _active,
      'triggers': [for (final trigger in _triggers) trigger.toJson()],
      'actions': [for (final action in _actions) action.toJson()],
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (widget.rule == null) {
        await api.post(ledgerPath(ledger, 'rules'), body);
      } else {
        await api.put(ledgerPath(ledger, 'rules/${widget.rule!.id}'), body);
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

  Widget _typeButton(String label, VoidCallback onTap) {
    final palette = Palette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              Icon(LucideIcons.chevronsUpDown, size: 16, color: palette.subtle),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    ref.watch(ruleOptionsProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(
            'Name',
            TextField(
              controller: _title,
              autofocus: widget.rule == null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Uber rides to Transport'),
            ),
            required: true,
          ),
          if (widget.groups.length > 1)
            _field(
              'Group',
              QuickPicks(
                items: [for (final group in widget.groups) (label: group.title, hint: null, active: group.id == _groupId, leading: null)],
                onPick: (index) => setState(() => _groupId = widget.groups[index].id),
              ),
            ),
          _field(
            'Runs when a transaction is',
            Segmented<String>(options: _runsOn, value: _triggerOn, onChanged: (value) => setState(() => _triggerOn = value)),
          ),
          const SizedBox(height: 4),
          Text('When', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Segmented<bool>(
            options: const {true: 'All are true', false: 'Any is true'},
            value: _strict,
            onChanged: (value) => setState(() => _strict = value),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _triggers.length; i++) _triggerRow(i, palette),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _triggers = [..._triggers, const RuleTrigger(type: 'description_contains', value: '')]),
              icon: const Icon(LucideIcons.plus, size: 18),
              label: const Text('Add condition'),
            ),
          ),
          const SizedBox(height: 8),
          Text('Then', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (var i = 0; i < _actions.length; i++) _actionRow(i),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _actions = [..._actions, const RuleAction(type: 'add_tag', value: '')]),
              icon: const Icon(LucideIcons.plus, size: 18),
              label: const Text('Add action'),
            ),
          ),
          const SizedBox(height: 8),
          SwitchRow(
            label: 'Skip the next rules in this group when this one matches',
            value: _stop,
            onChanged: (value) => setState(() => _stop = value),
          ),
          const SizedBox(height: 10),
          SwitchRow(label: 'Active', value: _active, onChanged: (value) => setState(() => _active = value)),
          const SizedBox(height: 20),
          FilledButton(onPressed: _ready ? _save : null, child: Text(_saving ? 'Saving...' : 'Save rule')),
        ],
      ),
    );
  }

  Widget _triggerRow(int index, Palette palette) {
    final trigger = _triggers[index];
    final needsValue = _needsValue('triggers', trigger.type);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _typeButton(triggerNames[trigger.type] ?? trigger.type, () async {
            final type = await _pickType('Condition', triggerNames, trigger.type);
            if (type != null) setState(() => _triggers = [..._triggers]..[index] = trigger.copyWith(type: type));
          }),
          if (needsValue) ...[
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('trigger-$index-${trigger.type}'),
              initialValue: trigger.value,
              onChanged: (value) => setState(() => _triggers[index] = trigger.copyWith(value: value)),
              decoration: const InputDecoration(hintText: 'Value'),
            ),
          ],
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Switch.adaptive(
                      value: trigger.negated,
                      onChanged: (value) => setState(() => _triggers[index] = trigger.copyWith(negated: value)),
                    ),
                    const Text('Not'),
                  ],
                ),
              ),
              if (_triggers.length > 1)
                IconButton(
                  tooltip: 'Remove',
                  icon: Icon(LucideIcons.trash2, size: 18, color: palette.negative),
                  onPressed: () => setState(() => _triggers = [..._triggers]..removeAt(index)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionRow(int index) {
    final palette = Palette.of(context);
    final action = _actions[index];
    final needsValue = _needsValue('actions', action.type);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _typeButton(actionNames[action.type] ?? action.type, () async {
            final type = await _pickType('Action', actionNames, action.type);
            if (type != null) setState(() => _actions = [..._actions]..[index] = action.copyWith(type: type));
          }),
          if (needsValue) ...[
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('action-$index-${action.type}'),
              initialValue: action.value,
              onChanged: (value) => setState(() => _actions[index] = action.copyWith(value: value)),
              decoration: const InputDecoration(hintText: 'Value'),
            ),
          ],
          if (_actions.length > 1)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Remove',
                icon: Icon(LucideIcons.trash2, size: 18, color: palette.negative),
                onPressed: () => setState(() => _actions = [..._actions]..removeAt(index)),
              ),
            ),
        ],
      ),
    );
  }
}
