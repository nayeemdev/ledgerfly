import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../api/models.dart';
import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/format.dart';
import '../../shared/widgets.dart';
import '../auth/session.dart';
import '../ledger/ledger_data.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final user = ref.watch(userProvider).value;
    final chevron = Icon(LucideIcons.chevronRight, size: 18, color: palette.subtle);

    return Scaffold(
      appBar: AppBar(title: const Text('Profile and security')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          ListRow(
            leading: const CategoryIcon(glyph: LucideIcons.user, color: 'sky', size: 44),
            title: user?.name ?? '',
            subtitle: user?.email,
            trailing: Icon(LucideIcons.pencil, size: 18, color: palette.subtle),
            onTap: user == null
                ? null
                : () => showAppSheet<bool>(
                    context,
                    title: 'Edit profile',
                    builder: (_) => _ProfileForm(user: user),
                  ),
          ),
          const _Heading('Sign in'),
          ListRow(
            leading: const CategoryIcon(glyph: LucideIcons.keyRound, color: 'amber', size: 40),
            title: 'Change password',
            trailing: chevron,
            onTap: () => showAppSheet<bool>(context, title: 'Change password', builder: (_) => const _PasswordForm()),
          ),
          ListRow(
            leading: const CategoryIcon(glyph: LucideIcons.shieldCheck, color: 'emerald', size: 40),
            title: 'Two-factor authentication',
            subtitle: user?.twoFactor == true
                ? 'On. Turn it off or get new recovery codes on the web app'
                : 'Off. Turn it on from the web app',
            trailing: Icon(
              user?.twoFactor == true ? LucideIcons.circleCheck : LucideIcons.circle,
              size: 20,
              color: user?.twoFactor == true ? palette.positive : palette.subtle,
            ),
            onTap: () => showSuccess(
              context,
              title: 'Manage this on the web app',
              message: 'Setting up two-factor authentication needs a QR code and a confirmed password, so it is done in the web app under Settings. Signing in here already asks for the code once it is on.',
              action: 'Got it',
            ),
          ),
          const _Heading('Developers'),
          ListRow(
            leading: const CategoryIcon(glyph: LucideIcons.terminal, color: 'violet', size: 40),
            title: 'API tokens',
            subtitle: 'For scripts and shortcuts',
            trailing: chevron,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TokensScreen())),
          ),
        ],
      ),
    );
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

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.user});

  final User user;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  late final _name = TextEditingController(text: widget.user.name);
  late final _email = TextEditingController(text: widget.user.email);
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  bool get _ready => _name.text.trim().isNotEmpty && _email.text.contains('@') && !_saving;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).patch('user/profile', {'name': _name.text.trim(), 'email': _email.text.trim()});
      ref.invalidate(userProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Name', required: true),
          TextField(controller: _name, textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {})),
          const SizedBox(height: 16),
          const FieldLabel('Email', required: true),
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, autocorrect: false, onChanged: (_) => setState(() {})),
          const SizedBox(height: 24),
          FilledButton(onPressed: _ready ? _save : null, child: Text(_saving ? 'Saving...' : 'Save changes')),
        ],
      ),
    );
  }
}

class _PasswordForm extends ConsumerStatefulWidget {
  const _PasswordForm();

  @override
  ConsumerState<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends ConsumerState<_PasswordForm> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready => _current.text.isNotEmpty && _next.text.length >= 8 && _next.text == _confirm.text && !_saving;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).put('user/password', {
        'current_password': _current.text,
        'password': _next.text,
        'password_confirmation': _confirm.text,
      });
      if (mounted) {
        Navigator.pop(context, true);
        showToast(context, 'Password changed. Your other devices were signed out.');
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
    final mismatch = _confirm.text.isNotEmpty && _next.text != _confirm.text;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Current password', required: true),
          TextField(controller: _current, obscureText: true, autofocus: true, onChanged: (_) => setState(() {})),
          const SizedBox(height: 16),
          const FieldLabel('New password', required: true),
          TextField(controller: _next, obscureText: true, onChanged: (_) => setState(() {})),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('At least 8 characters.', style: TextStyle(color: palette.muted, fontSize: 12.5)),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Confirm new password', required: true),
          TextField(
            controller: _confirm,
            obscureText: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(errorText: mismatch ? 'The passwords do not match' : null),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _ready ? _save : null, child: Text(_saving ? 'Saving...' : 'Change password')),
        ],
      ),
    );
  }
}

class TokensScreen extends ConsumerWidget {
  const TokensScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final created = await showAppSheet<String>(context, title: 'New API token', builder: (_) => const _TokenForm());
    if (created == null || !context.mounted) return;
    await showAppSheet<void>(
      context,
      title: 'Copy your token',
      builder: (_) => _TokenReveal(token: created),
    );
  }

  Future<void> _revoke(BuildContext context, WidgetRef ref, ApiToken token) async {
    final confirmed = await showConfirm(
      context,
      icon: LucideIcons.trash2,
      title: 'Revoke ${token.name}?',
      message: 'Anything using this token stops working straight away.',
      confirm: 'Revoke',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(apiProvider).delete('tokens/${token.id}');
      ref.invalidate(tokensProvider);
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ref.watch(tokensProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('API tokens'),
        actions: [IconButton(tooltip: 'New token', icon: const Icon(LucideIcons.plus), onPressed: () => _create(context, ref))],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(tokensProvider.future),
        child: AsyncView(
          value: tokens,
          onRetry: () => ref.invalidate(tokensProvider),
          builder: (tokens) => tokens.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    EmptyState(
                      icon: LucideIcons.terminal,
                      title: 'No tokens yet',
                      message: 'Tokens let scripts and shortcuts use your ledgers without your password.',
                    ),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    for (final token in tokens)
                      ListRow(
                        leading: const CategoryIcon(glyph: LucideIcons.key, color: 'violet', size: 40),
                        title: token.name,
                        subtitle:
                            '${token.fullAccess ? 'Full access' : 'Quick add only'} · ${token.lastUsedAt == null ? 'Never used' : 'Last used ${formatDate(token.lastUsedAt!)}'}',
                        trailing: Icon(LucideIcons.trash2, size: 18, color: Palette.of(context).subtle),
                        onTap: () => _revoke(context, ref, token),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _TokenForm extends ConsumerStatefulWidget {
  const _TokenForm();

  @override
  ConsumerState<_TokenForm> createState() => _TokenFormState();
}

class _TokenFormState extends ConsumerState<_TokenForm> {
  final _name = TextEditingController();
  bool _full = false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final response = await ref.read(apiProvider).post('tokens', {
        'name': _name.text.trim(),
        'abilities': [_full ? '*' : 'quick-entry'],
      });
      ref.invalidate(tokensProvider);
      if (mounted) Navigator.pop(context, (response as Json)['token'] as String);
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
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'iPhone shortcut'),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Access'),
          Segmented<bool>(
            options: const {false: 'Quick add only', true: 'Full access'},
            value: _full,
            onChanged: (value) => setState(() => _full = value),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _full ? 'Can read and change everything you can.' : 'Can only add transactions. Safest for shortcuts and widgets.',
              style: TextStyle(color: palette.muted, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _name.text.trim().isEmpty || _saving ? null : _save,
            child: Text(_saving ? 'Creating...' : 'Create token'),
          ),
        ],
      ),
    );
  }
}

class _TokenReveal extends StatelessWidget {
  const _TokenReveal({required this.token});

  final String token;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This is the only time the token is shown. Copy it somewhere safe now.',
            style: TextStyle(color: palette.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(14)),
            child: SelectableText(token, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(LucideIcons.copy, size: 18),
            label: const Text('Copy token'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: token));
              if (context.mounted) showToast(context, 'Token copied');
            },
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ],
      ),
    );
  }
}
