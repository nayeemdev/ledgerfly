import 'package:flutter_test/flutter_test.dart';
import 'package:ledgerfly/features/messages/message_parser.dart';
import 'package:ledgerfly/shared/text_values.dart';

typedef Expected = ({String type, String amount, String? currency, String? payee, String? digits, String? fee});

Expected? read(String text) {
  final parsed = parseMessage(text);
  if (parsed == null) return null;
  return (
    type: parsed.type,
    amount: parsed.amount,
    currency: parsed.currency,
    payee: parsed.payee,
    digits: parsed.accountDigits,
    fee: parsed.fee,
  );
}

void main() {
  group('reads', () {
    const cases = <String, Expected>{
      'Payment Tk 500.00 to SHWAPNO DHANMONDI successful. Ref 1. Fee Tk 0.00. Balance Tk 1,234.56. TrxID ABC1234XYZ at 02/01/2027 12:34': (
        type: 'withdrawal',
        amount: '500',
        currency: 'BDT',
        payee: 'SHWAPNO DHANMONDI',
        digits: null,
        fee: null,
      ),
      'Send Money Tk 1,250.50 to 01700000000 successful. Ref rent. Fee Tk 5.00. Balance Tk 90.00. TrxID ABC at 02/01/2027 12:34': (
        type: 'withdrawal',
        amount: '1250.50',
        currency: 'BDT',
        payee: '01700000000',
        digits: null,
        fee: '5',
      ),
      'You have received Tk 2,000.00 from 01700000000. Fee Tk 0.00. Balance Tk 3,000.00. TrxID ABC at 02/01/2027 12:34': (
        type: 'deposit',
        amount: '2000',
        currency: 'BDT',
        payee: '01700000000',
        digits: null,
        fee: null,
      ),
      'Cash Out Tk 2,000.00 to 01700000000 successful. Fee Tk 37.00. Balance Tk 10.00. TrxID ABC': (
        type: 'transfer',
        amount: '2000',
        currency: 'BDT',
        payee: null,
        digits: null,
        fee: '37',
      ),
      'BDT 3,450.00 has been debited from your A/C 123***4567 at AGORA GULSHAN on 02-01-27. Avl Bal: BDT 20,000.00. Never share your OTP or PIN.':
          (type: 'withdrawal', amount: '3450', currency: 'BDT', payee: 'AGORA GULSHAN', digits: '4567', fee: null),
      'Your card ending 9876 was charged \$12.50 at Blue Bottle Coffee, San Francisco.': (
        type: 'withdrawal',
        amount: '12.50',
        currency: null,
        payee: 'Blue Bottle Coffee',
        digits: '9876',
        fee: null,
      ),
      'Rs.499.00 spent on your Bank Card XX1234 at AMAZON on 01-Jan-27. Avl Limit: Rs.50,000': (
        type: 'withdrawal',
        amount: '499',
        currency: null,
        payee: 'AMAZON',
        digits: '1234',
        fee: null,
      ),
      'INR 50,000.00 credited to your A/c XX4321 on 31-12-26 from ACME TECH LTD. Available balance is INR 61,000.00': (
        type: 'deposit',
        amount: '50000',
        currency: 'INR',
        payee: 'ACME TECH LTD',
        digits: '4321',
        fee: null,
      ),
      'AED 300 withdrawn at ATM Marina Mall from account 0012345678.': (
        type: 'transfer',
        amount: '300',
        currency: 'AED',
        payee: null,
        digits: '5678',
        fee: null,
      ),
      'Refund of 1.234,50 EUR from ZALANDO to your card **5555': (
        type: 'deposit',
        amount: '1234.50',
        currency: 'EUR',
        payee: 'ZALANDO',
        digits: '5555',
        fee: null,
      ),
      'Paid £4.20 at Pret with Everyday Card': (
        type: 'withdrawal',
        amount: '4.20',
        currency: 'GBP',
        payee: 'Pret',
        digits: null,
        fee: null,
      ),
    };
    cases.forEach((text, expected) => test(text, () => expect(read(text), expected)));
  });

  group('ignores', () {
    for (final text in [
      '123456 is your OTP for payment of BDT 500.00 at DARAZ. Do not share it.',
      'Do not share your OTP 123456 for txn of BDT 500 at DARAZ',
      'Your transaction of BDT 500.00 at DARAZ was declined due to insufficient balance.',
      'Get cashback up to Tk 200 on payment at any outlet!',
      'Your credit card bill of BDT 5,000.00 is due on 15-01-2027.',
      'BDT 700 will be debited from your account on 5 January for NETFLIX.',
      'Your current balance is BDT 5,000.00.',
      'Lunch at 1? I paid last time',
      '',
    ]) {
      test(text, () => expect(parseMessage(text), isNull));
    }
  });

  test('plain amounts', () {
    expect(
      [
        for (final raw in ['1,23,456.70', '1.234,5', '1,000', '0.50', '12.', '0.00', 'abc']) plainAmount(raw),
      ],
      ['123456.70', '1234.50', '1000', '0.50', '12', null, null],
    );
  });

  test('dates follow the local order and ignore ones that cannot be right', () {
    final now = DateTime(2027, 3, 20);
    DateTime? find(String text, {bool monthFirst = false}) => findDate(text, now: now, monthFirst: monthFirst);
    expect(find('at 03/02/2027 12:34'), DateTime(2027, 2, 3));
    expect(find('at 03/02/2027 12:34', monthFirst: true), DateTime(2027, 3, 2));
    expect(find('on 25/02/27', monthFirst: true), DateTime(2027, 2, 25));
    expect(find('on 01-Jan-27.'), DateTime(2027));
    expect(find('2027-03-19'), DateTime(2027, 3, 19));
    expect(find('expires 31/12/2027'), isNull);
    expect(find('31/02/2027'), isNull);
  });
}
