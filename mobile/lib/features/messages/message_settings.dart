import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sms_inbox/sms_inbox.dart';
import 'package:workmanager/workmanager.dart';

import '../auth/session.dart';
import '../notifications/background_alerts.dart';
import 'message_parser.dart';

const messagesTask = 'com.nayeemdev.ledgerfly.messages';
const _sendersKey = 'sms_senders';
const _sinceKey = 'sms_since';
const _notifiedKey = 'sms_notified';

final smsInboxProvider = Provider((ref) => const SmsInbox());

Future<List<String>> readSenders(FlutterSecureStorage storage) async =>
    (jsonDecode(await storage.read(key: _sendersKey) ?? '[]') as List).cast<String>();

Future<DateTime?> _readTime(FlutterSecureStorage storage, String key) async {
  final millis = int.tryParse(await storage.read(key: key) ?? '');
  return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
}

Future<void> _writeTime(FlutterSecureStorage storage, String key, DateTime time) =>
    storage.write(key: key, value: '${time.millisecondsSinceEpoch}');

/// New messages from the chosen senders, or nothing when reading is off or no longer allowed.
Future<List<Sms>> readNewSms(FlutterSecureStorage storage, SmsInbox inbox) async {
  final senders = await readSenders(storage);
  final since = await _readTime(storage, _sinceKey);
  if (senders.isEmpty || since == null || !await inbox.isAvailable() || !await inbox.hasPermission()) return const [];
  return inbox.messages(since: since, senders: senders);
}

Future<void> markSmsRead(FlutterSecureStorage storage, DateTime until) => _writeTime(storage, _sinceKey, until);

/// Runs in the background. It only says that something is waiting; the app adds it to the list when it opens, so two
/// processes never write that list at once.
Future<void> notifyNewSms() async {
  const storage = FlutterSecureStorage();
  final found = [
    for (final sms in await readNewSms(storage, const SmsInbox()))
      if (parseMessage(sms.text) != null) sms,
  ];
  if (found.isEmpty) return;
  final notified = await _readTime(storage, _notifiedKey);
  if (notified != null && !found.last.receivedAt.isAfter(notified)) return;

  await showAlert(
    id: messagesTask.hashCode,
    title: 'Bank messages',
    body: found.length == 1 ? '1 transaction to review' : '${found.length} transactions to review',
    path: '/review',
  );
  await _writeTime(storage, _notifiedKey, found.last.receivedAt);
}

/// The senders whose messages are read. Empty means reading is off.
final smsSendersProvider = AsyncNotifierProvider<SmsSendersNotifier, List<String>>(SmsSendersNotifier.new);

class SmsSendersNotifier extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() => readSenders(ref.read(storageProvider));

  Future<void> set(List<String> senders) async {
    final storage = ref.read(storageProvider);
    final wasOff = (await readSenders(storage)).isEmpty;
    if (senders.isEmpty) {
      if (!wasOff) await Workmanager().cancelByUniqueName(messagesTask);
    } else if (wasOff) {
      // Start from now: older transactions may already have been added by hand.
      await markSmsRead(storage, DateTime.now());
      await requestAlertPermission();
      await Workmanager().registerPeriodicTask(
        messagesTask,
        messagesTask,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    }
    await storage.write(key: _sendersKey, value: jsonEncode(senders));
    state = AsyncData(senders);
  }
}

final smsAccessProvider = FutureProvider.autoDispose<({bool available, bool allowed})>((ref) async {
  final inbox = ref.watch(smsInboxProvider);
  final available = await inbox.isAvailable();
  return (available: available, allowed: available && await inbox.hasPermission());
});

/// Senders of recent messages that read as transactions, with how many each one sent.
final smsCandidatesProvider = FutureProvider.autoDispose<Map<String, int>>((ref) async {
  final messages = await ref.watch(smsInboxProvider).messages(since: DateTime.now().subtract(const Duration(days: 90)));
  final counts = <String, int>{};
  for (final sms in messages) {
    if (parseMessage(sms.text) != null) counts.update(sms.sender, (count) => count + 1, ifAbsent: () => 1);
  }
  return Map.fromEntries(counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
});
