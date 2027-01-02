import 'package:flutter/services.dart';

import '../../shared/text_values.dart';

const _channel = MethodChannel('com.nayeemdev.ledgerfly/text');

typedef TextLine = ({String text, double left, double top, double height});
typedef ReceiptDetails = ({String? shop, String? total, DateTime? date});

/// Reads the shop, total and date from a receipt photo. The photo is read on the phone.
Future<ReceiptDetails> readReceipt(String path, {required bool monthFirst}) async {
  final lines = await _channel.invokeListMethod<Map<Object?, Object?>>('recognize', path) ?? const [];
  return parseReceipt([
    for (final line in lines)
      (text: line['text']! as String, left: line['left']! as double, top: line['top']! as double, height: line['height']! as double),
  ], monthFirst: monthFirst);
}

final _grandTotal = RegExp(
  r'\b(?:grand total|total (?:amount|payable|due)|amount (?:due|payable)|balance due|net (?:total|amount|payable))\b',
  caseSensitive: false,
);
final _total = RegExp(r'\btotal\b', caseSensitive: false);
final _otherTotal = RegExp(
  r'\b(?:sub[ -]?total|total (?:items?|qty|quantity|savings?|saved|discount|tax|vat|points))\b',
  caseSensitive: false,
);

/// Does not match the start of an amount whose end was misread, so `1,207.5O` gives nothing rather than 1207.
final _amount = RegExp(r'(?<![\w.,/:-])\d[\d,]*(?:[.,]\d{1,2})?(?![\w/:%-]|[.,]\w)');

/// Recognizers often put a space beside a separator, as in `1,207 .50` and `1, 150.00`.
final _brokenNumber = RegExp(r'(?<=\d) ?([.,]) ?(?=\d{2,3}\b)');
final _notAShop = RegExp(
  r'\b(?:receipt|invoice|tax|vat|bin|tel|phone|mobile|date|time|welcome|thank|cash memo|bill no|order|www|https?)\b|[@]|\.com',
  caseSensitive: false,
);

ReceiptDetails parseReceipt(List<TextLine> lines, {bool monthFirst = false, DateTime? now}) {
  final rows = _rows(lines);
  return (
    shop: rows.take(5).where((row) => RegExp(r'\p{L}{3}', unicode: true).hasMatch(row) && !_notAShop.hasMatch(row)).firstOrNull,
    total: _amountIn(rows, _grandTotal) ?? _amountIn(rows, _total),
    date: findDate(rows.join('\n'), monthFirst: monthFirst, now: now),
  );
}

/// Joins what was printed on one line, since a label and its amount are far apart and read as separate pieces.
List<String> _rows(List<TextLine> lines) {
  double middle(TextLine line) => line.top + line.height / 2;
  final rows = <List<TextLine>>[];
  for (final line in [...lines]..sort((a, b) => middle(a).compareTo(middle(b)))) {
    final row = rows.lastOrNull;
    if (row != null && (middle(line) - middle(row.last)).abs() < line.height / 2) {
      row.add(line);
    } else {
      rows.add([line]);
    }
  }
  return [
    for (final row in rows)
      (row..sort((a, b) => a.left.compareTo(b.left)))
          .map((line) => line.text.trim())
          .join(' ')
          .replaceAllMapped(_brokenNumber, (match) => match[1]!),
  ];
}

/// The amount at the end of the last row matching [label], or alone on the row below it.
String? _amountIn(List<String> rows, RegExp label) {
  for (var i = rows.length - 1; i >= 0; i--) {
    if (!label.hasMatch(rows[i]) || _otherTotal.hasMatch(rows[i])) continue;
    final below = i + 1 < rows.length && !RegExp(r'\p{L}{4}', unicode: true).hasMatch(rows[i + 1]) ? rows[i + 1] : '';
    for (final row in [rows[i], below]) {
      final amount = _amount.allMatches(row).lastOrNull?[0];
      if (amount != null && plainAmount(amount) != null) return plainAmount(amount);
    }
  }
  return null;
}
