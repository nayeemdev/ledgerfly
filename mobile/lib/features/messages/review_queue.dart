import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../shared/format.dart';
import '../auth/session.dart';
import '../ledger/ledger_data.dart';
import '../transactions/outbox.dart';
import '../widgets/widget_sync.dart';
import 'message_parser.dart';
import 'message_settings.dart';

/// Written by the iOS shortcut action in AddExpenseIntent.swift.
const _shortcutKey = 'incoming_messages';
const _accountsKey = 'message_accounts';

/// A bank message that reads as a transaction and waits for the user to confirm it.
class DetectedMessage {
  const DetectedMessage({required this.text, required this.receivedAt, required this.parsed, this.sender});

  static DetectedMessage? from({required String text, required DateTime receivedAt, String? sender}) {
    final parsed = parseMessage(text);
    return parsed == null ? null : DetectedMessage(text: text, receivedAt: receivedAt, parsed: parsed, sender: sender);
  }

  static DetectedMessage? fromJson(Json json) => from(
    text: json['text'] as String,
    sender: json['sender'] as String?,
    receivedAt: DateTime.parse(json['received_at'] as String).toLocal(),
  );

  final String text;
  final String? sender;
  final DateTime receivedAt;
  final ParsedMessage parsed;

  Json toJson() => {'text': text, 'sender': sender, 'received_at': receivedAt.toUtc().toIso8601String()};

  String get title => parsed.payee ?? sender ?? (parsed.incoming ? 'Money received' : 'Payment');

  bool sameAs(DetectedMessage other) => text == other.text && sender == other.sender && receivedAt.isAtSameMomentAs(other.receivedAt);

  /// The account this message is about: the one picked last time for the same card or sender, or the only one whose
  /// number ends with the digits in the message.
  Account? accountIn(List<Account> accounts, String ledgerId, Map<String, String> remembered) {
    final known = remembered[_hint(ledgerId)];
    final picked = accounts.where((account) => account.id == known).firstOrNull;
    final digits = parsed.accountDigits;
    if (picked != null || digits == null) return picked;
    final matches = accounts.where(
      (account) => [account.accountNumber, account.iban].any((number) => number?.trim().endsWith(digits) ?? false),
    );
    return matches.length == 1 ? matches.first : null;
  }

  String? _hint(String ledgerId) {
    final source = parsed.accountDigits ?? sender;
    return source == null ? null : '$ledgerId|$source';
  }

  /// A transaction already in the ledger that is probably this one, entered by hand or imported.
  Transaction? matchIn(Iterable<Transaction> transactions) => transactions
      .where(
        (transaction) =>
            transaction.type == parsed.type &&
            double.tryParse(transaction.amount) == double.parse(parsed.amount) &&
            (Dates.dateOnly(receivedAt).difference(transaction.date).inHours / 24).round().abs() <= 1,
      )
      .firstOrNull;
}

/// Fills the add screen from [message]. [account] is the one it is about, when known.
class MessageDraft {
  const MessageDraft(this.message, this.account);

  final DetectedMessage message;
  final Account? account;
}

/// Whether the message names another currency than the account uses, so its amount cannot be saved as is.
bool isForeign(ParsedMessage parsed, Account? account, Ledger ledger) =>
    parsed.currency != null && parsed.currency != (account?.currency ?? ledger.currency).code;

/// Which account was last used for each card number or sender, so it only has to be picked once.
final messageAccountsProvider = AsyncNotifierProvider<MessageAccountsNotifier, Map<String, String>>(MessageAccountsNotifier.new);

class MessageAccountsNotifier extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() async =>
      (jsonDecode(await ref.read(storageProvider).read(key: _accountsKey) ?? '{}') as Map).cast<String, String>();

  Future<void> remember(DetectedMessage message, String ledgerId, String accountId) async {
    final hint = message._hint(ledgerId);
    if (hint == null) return;
    final accounts = {...await future, hint: accountId};
    await ref.read(storageProvider).write(key: _accountsKey, value: jsonEncode(accounts));
    state = AsyncData(accounts);
  }
}

final reviewProvider = AsyncNotifierProvider<ReviewNotifier, List<DetectedMessage>>(ReviewNotifier.new);

class ReviewNotifier extends AsyncNotifier<List<DetectedMessage>> {
  bool _collecting = false;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/review.json');

  @override
  Future<List<DetectedMessage>> build() async {
    final file = await _file();
    if (!await file.exists()) return const [];
    return [for (final item in jsonDecode(await file.readAsString()) as List) ?DetectedMessage.fromJson(item as Json)];
  }

  Future<void> _store(List<DetectedMessage> messages) async {
    await (await _file()).writeAsString(jsonEncode([for (final message in messages) message.toJson()]), flush: true);
    state = AsyncData(messages);
  }

  /// Adds messages that arrived by SMS or from the iOS shortcut since last time.
  Future<void> collect() async {
    if (_collecting) return;
    _collecting = true;
    try {
      final storage = ref.read(storageProvider);
      final sms = await readNewSms(storage, ref.read(smsInboxProvider));
      await _add([for (final item in sms) ?DetectedMessage.from(text: item.text, sender: item.sender, receivedAt: item.receivedAt)]);
      // Only after they are stored, so an interruption repeats the read instead of losing messages.
      if (sms.isNotEmpty) await markSmsRead(storage, sms.last.receivedAt);

      if (Platform.isIOS) {
        await HomeWidget.setAppGroupId(appGroup);
        final shared = await HomeWidget.getWidgetData<String>(_shortcutKey);
        if (shared != null) {
          await HomeWidget.saveWidgetData<String>(_shortcutKey, null);
          await _add([for (final item in jsonDecode(shared) as List) ?DetectedMessage.fromJson(item as Json)]);
        }
      }
    } finally {
      _collecting = false;
    }
  }

  Future<void> _add(List<DetectedMessage> found) async {
    final current = await future;
    final fresh = found.where((message) => !current.any(message.sameAs)).toList();
    if (fresh.isEmpty) return;
    await _store([...current, ...fresh]..sort((a, b) => b.receivedAt.compareTo(a.receivedAt)));
  }

  Future<void> remove(DetectedMessage message) async => _store((await future).where((item) => !item.sameAs(message)).toList());

  Future<void> clear() async {
    if (Platform.isIOS) {
      await HomeWidget.setAppGroupId(appGroup);
      await HomeWidget.saveWidgetData<String>(_shortcutKey, null);
    }
    await _store(const []);
  }

  /// Saves the transaction as detected. Returns false when it was kept on the device because the server is unreachable.
  Future<bool> save(DetectedMessage message, {required String ledgerId, required String accountId}) async {
    final parsed = message.parsed;
    final body = {
      'transactions': [
        {
          'type': parsed.type,
          'date': isoDate(message.receivedAt),
          'description': message.title,
          'amount': parsed.amount,
          if (parsed.incoming) ...{'source_name': message.title, 'destination_id': accountId},
          if (!parsed.incoming) ...{'source_id': accountId, 'destination_name': message.title},
        },
      ],
      if (parsed.fee != null) 'fee': {'amount': parsed.fee, 'included': false},
    };
    var online = true;
    try {
      await ref.read(apiProvider).post('ledgers/$ledgerId/transactions', body);
      refreshLedgerData(ref.invalidate);
    } on ApiException catch (error) {
      if (error.status != null) rethrow;
      await ref.read(outboxProvider.notifier).add(ledgerId, body);
      online = false;
    }
    await remove(message);
    return online;
  }
}
