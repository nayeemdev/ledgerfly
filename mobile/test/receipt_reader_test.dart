import 'package:flutter_test/flutter_test.dart';
import 'package:ledgerfly/features/receipts/receipt_reader.dart';

/// Lines in the order recognizers return them: a column of labels, then a column of amounts.
List<TextLine> columns(List<(String, String)> rows) => [
  for (final (index, row) in rows.indexed) (text: row.$1, left: 10, top: index * 30, height: 20),
  for (final (index, row) in rows.indexed)
    if (row.$2.isNotEmpty) (text: row.$2, left: 300, top: index * 30 + 3, height: 20),
];

void main() {
  final now = DateTime(2027, 1, 2);

  test('takes the grand total over subtotal, tax, cash and change', () {
    final details = parseReceipt(
      columns([
        ('SALES RECEIPT', ''),
        ('Shwapno Dhanmondi', ''),
        ('Tel: 01700000000', ''),
        ('Date: 01/01/2027', '14:05'),
        ('Rice 5kg', '450.00'),
        ('Sub Total', '1,150.00'),
        ('VAT 5%', '57.50'),
        ('Total', '1,207.50'),
        ('Discount', '-7.50'),
        ('Net Payable', '1,200.00'),
        ('Cash', '1,500.00'),
        ('Change', '300.00'),
      ]),
      now: now,
    );
    expect(details, (shop: 'Shwapno Dhanmondi', total: '1200', date: DateTime(2027)));
  });

  test('reads a plain total and an amount printed below its label', () {
    expect(parseReceipt(columns([('Cafe', ''), ('Total', '\$12.50')]), now: now).total, '12.50');
    expect(parseReceipt(columns([('Cafe', ''), ('Amount due', ''), ('€8,40', '')]), now: now).total, '8.40');
  });

  test('keeps the cents when the recognizer splits or garbles them', () {
    String? total(String amount) => parseReceipt(columns([('Cafe', ''), ('Grand Total', amount)]), now: now).total;
    expect([total('1,207 .50'), total('1,207. 50'), total('1, 207 . 50')], everyElement('1207.50'));
    expect(total('1,207.5O'), isNull);
  });

  test('guesses nothing when there is no total', () {
    expect(parseReceipt(columns([('Total items', '3'), ('Milk', '90.00')]), now: now).total, isNull);
    expect(parseReceipt(const []), (shop: null, total: null, date: null));
  });
}
