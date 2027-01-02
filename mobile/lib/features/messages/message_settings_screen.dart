import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme.dart';
import '../../shared/category_style.dart';
import '../../shared/widgets.dart';
import 'message_settings.dart';
import 'review_queue.dart';

const _shortcutSteps = [
  'In Shortcuts, open Automation, tap +, and choose Message. Pick the bank as the sender and turn on Run Immediately.',
  'Add the LedgerFly action "Add bank message" and set its message to the Shortcut Input.',
  'For Apple Pay, choose Transaction instead and write the message as: Paid [Amount] at [Merchant].',
];

class MessageSettingsScreen extends ConsumerWidget {
  const MessageSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final waiting = ref.watch(reviewProvider).value?.length ?? 0;
    final sms = ref.watch(smsAccessProvider).value;
    final chevron = Icon(LucideIcons.chevronRight, size: 18, color: palette.subtle);

    return Scaffold(
      appBar: AppBar(title: const Text('Bank messages')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                ListRow(
                  leading: const CategoryIcon(glyph: LucideIcons.listChecks, color: 'violet', size: 40),
                  title: 'To review',
                  subtitle: waiting == 0 ? 'Nothing waiting' : '$waiting waiting',
                  trailing: chevron,
                  onTap: () => context.push('/review'),
                ),
                ListRow(
                  leading: const CategoryIcon(glyph: LucideIcons.clipboardPaste, color: 'sky', size: 40),
                  title: 'Paste a message',
                  trailing: chevron,
                  onTap: () => context.push('/capture'),
                ),
              ],
            ),
          ),
          if (sms?.available ?? false) _SmsSection(allowed: sms!.allowed),
          if (Platform.isIOS) ...[
            const SectionHeader('Add messages automatically'),
            SurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, step) in _shortcutSteps.indexed)
                    Padding(
                      padding: EdgeInsets.only(top: index == 0 ? 0 : 10),
                      child: Text('${index + 1}. $step'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SmsSection extends ConsumerWidget {
  const _SmsSection({required this.allowed});

  final bool allowed;

  Future<void> _allow(BuildContext context, WidgetRef ref) async {
    final agreed = await showConfirm(
      context,
      icon: LucideIcons.messageSquareText,
      title: 'Read bank messages?',
      message:
          'LedgerFly reads the text messages on this phone to find payments, including in the background. Messages stay on the phone. '
          'Only the amount, name, date and account of a transaction you save are sent to your server.',
      confirm: 'Continue',
      destructive: false,
    );
    if (!agreed) return;
    final granted = await ref.read(smsInboxProvider).requestPermission();
    ref.invalidate(smsAccessProvider);
    if (!granted && context.mounted) showToast(context, 'SMS access is off. You can allow it in your phone settings.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final chosen = ref.watch(smsSendersProvider).value ?? const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Read text messages from'),
        if (!allowed)
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Find payments in messages from your bank and add them to your review list.', style: TextStyle(color: palette.muted)),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => _allow(context, ref), child: const Text('Allow SMS access')),
              ],
            ),
          )
        else
          AsyncView(
            value: ref.watch(smsCandidatesProvider),
            onRetry: () => ref.invalidate(smsCandidatesProvider),
            builder: (found) {
              final senders = {...found.keys, ...chosen};
              if (senders.isEmpty) {
                return const EmptyState(
                  icon: LucideIcons.messageSquareText,
                  title: 'No bank messages found',
                  message: 'Nothing from the last 90 days reads like a payment.',
                );
              }
              return SurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final sender in senders)
                      ListRow(
                        leading: const CategoryIcon(glyph: LucideIcons.messageSquareText, color: 'teal', size: 40),
                        title: sender,
                        subtitle: '${found[sender] ?? 0} in the last 90 days',
                        trailing: Switch.adaptive(
                          value: chosen.contains(sender),
                          activeTrackColor: palette.primary,
                          onChanged: (on) => ref
                              .read(smsSendersProvider.notifier)
                              .set(on ? [...chosen, sender] : chosen.where((item) => item != sender).toList()),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
