import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Sms {
  const Sms({required this.sender, required this.text, required this.receivedAt});

  final String sender;
  final String text;
  final DateTime receivedAt;
}

class SmsInbox {
  const SmsInbox();

  static const _channel = MethodChannel('com.nayeemdev.sms_inbox');

  /// Whether this build asks for SMS access at all. Builds for Google Play leave it out.
  Future<bool> isAvailable() async =>
      defaultTargetPlatform == TargetPlatform.android && await _channel.invokeMethod<bool>('isAvailable') == true;

  Future<bool> hasPermission() async => await _channel.invokeMethod<bool>('hasPermission') == true;

  Future<bool> requestPermission() async => await _channel.invokeMethod<bool>('requestPermission') == true;

  /// Messages received after [since], oldest first, limited to [senders] when given.
  Future<List<Sms>> messages({required DateTime since, List<String>? senders}) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('messages', {
      'since': since.millisecondsSinceEpoch,
      'senders': senders,
    });
    return [
      for (final row in rows ?? const <Map<Object?, Object?>>[])
        Sms(
          sender: row['sender']! as String,
          text: row['text']! as String,
          receivedAt: DateTime.fromMillisecondsSinceEpoch(row['received_at']! as int),
        ),
    ];
  }
}
