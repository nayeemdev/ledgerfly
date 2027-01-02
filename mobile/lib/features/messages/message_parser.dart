import '../../shared/text_values.dart';

/// A money movement read from a bank or wallet message.
class ParsedMessage {
  const ParsedMessage({
    required this.type,
    required this.amount,
    required this.incoming,
    this.currency,
    this.fee,
    this.payee,
    this.accountDigits,
  });

  /// `withdrawal`, `deposit`, or `transfer` for cash moving in or out of the account.
  final String type;
  final String amount;

  /// Whether the money arrived in the account the message is about.
  final bool incoming;

  /// Only set when the message names one currency for certain. `\$` and `Rs` are shared by several.
  final String? currency;
  final String? fee;
  final String? payee;

  /// The last digits of the account or card number.
  final String? accountDigits;
}

const _symbols = {'৳': 'BDT', 'tk': 'BDT', 'taka': 'BDT', '₹': 'INR', '€': 'EUR', '£': 'GBP', 'rm': 'MYR'};

const _currency =
    r'BDT|INR|PKR|LKR|NPR|USD|EUR|GBP|AED|SAR|QAR|KWD|BHD|OMR|MYR|SGD|AUD|CAD|JPY|CNY|THB|IDR|PHP|TRY|CHF|HKD|NZD|ZAR|KES|NGN|GHS|EGP|Taka|Tk|RM|Rs|[৳₹€£$]';

final _money = RegExp(
  '(?:(?<![A-Za-z])($_currency)\\.?\\s?(\\d[\\d,.]*))|(?:(?<![\\w.,])(\\d[\\d,.]*)\\s?($_currency)(?![A-Za-z]))',
  caseSensitive: false,
);

/// "Never share your OTP" is added to ordinary alerts, so it must not make them look like one.
final _warning = RegExp(r"[^.!\n]*\b(?:never|do not|don't|dont)\s+(?:share|disclose)\b[^.!\n]*", caseSensitive: false);

final _notATransaction = RegExp(
  r'\b(?:otp|one[- ]time (?:password|pin|code)|verification code|security code|passcode'
  r'|failed|declined|unsuccessful|not successful|rejected|insufficient|cancell?ed|could not be'
  r'|will be|is due|due (?:on|date|by)|minimum due|payment request|has requested|up ?to|eligible|pre-?approved|apply now)\b',
  caseSensitive: false,
);

final _refund = RegExp(r'\b(?:refund(?:ed)?|reversed|reversal)\b', caseSensitive: false);
final _cashIn = RegExp(r'\b(?:cash ?in|add(?:ed)? money|cash deposit(?:ed)?)\b', caseSensitive: false);
final _cashOut = RegExp(r'\b(?:atm|cash ?out|cash withdrawal|withdrawn|withdrawal|withdrew)\b', caseSensitive: false);
final _strong = RegExp(
  r'\b(?:(credited|received|deposited)|debited|spent|paid|purchased?|sent|send money|charged?|transferred)\b',
  caseSensitive: false,
);
final _weak = RegExp(r'\b(?:payment|transaction|txn|used|recharged?|bill pay)\b', caseSensitive: false);

final _balanceBefore = RegExp(r'\b(?:bal(?:ance)?|avl|avail\w*|limit|outstanding)\b[^.;\n]{0,20}$', caseSensitive: false);
final _feeBefore = RegExp(r'\b(?:fee|charges?|vat)\b[\s:.=]*(?:is\s+|of\s+)?$', caseSensitive: false);

final _masked = RegExp(r'\d*[*xX]{2,}[\s-]*(\d{3,6})\b');
final _named = RegExp(r'\b(?:ending(?: in| with)?|a/?c(?:count)?|acct|card)(?:\s*no)?[\s.:*xX#-]*(\d{3,})\b', caseSensitive: false);

const _name = r"([\p{L}\d][\p{L}\d&'’*./@_ -]*?)";
const _nameEnd =
    r'(?=\s+(?:on|at|is|was|has|via|using|with|for|from|to|ref|dated|successful(?:ly)?|trxid|txn|fee|bal|balance|avl|avail\w*)\b|\.\s|\.?$|[,;:()\n])';
final _paidTo = RegExp('\\b(?:at|to|towards)\\s+(?:vpa\\s+)?$_name$_nameEnd', caseSensitive: false, unicode: true, multiLine: true);
final _paidFrom = RegExp('\\b(?:from|by)\\s+(?:vpa\\s+)?$_name$_nameEnd', caseSensitive: false, unicode: true, multiLine: true);
final _notAName = RegExp(r'^(?:your?|our|the|a/?c|acct?|account|card|us)\b', caseSensitive: false);
final _phone = RegExp(r'^\+?\d{8,}$');

/// Reads one money movement from a message, or returns null for anything else: passcodes, offers, reminders and
/// payments that did not go through.
ParsedMessage? parseMessage(String message) {
  final text = message.replaceAll(_warning, ' ').trim();
  if (_notATransaction.hasMatch(text)) return null;

  final kind = _kind(text);
  if (kind == null) return null;
  final (type, incoming) = kind;

  RegExpMatch? money;
  String? fee;
  for (final match in _money.allMatches(text)) {
    final before = text.substring(0, match.start);
    if (_balanceBefore.hasMatch(before)) continue;
    if (_feeBefore.hasMatch(before)) {
      fee ??= plainAmount(match[2] ?? match[3]!);
      continue;
    }
    if (money == null && plainAmount(match[2] ?? match[3]!) != null) money = match;
  }
  if (money == null) return null;

  final unit = (money[1] ?? money[4]!).toUpperCase();
  return ParsedMessage(
    type: type,
    incoming: incoming,
    amount: plainAmount(money[2] ?? money[3]!)!,
    currency: _symbols[unit.toLowerCase()] ?? (unit.length == 3 ? unit : null),
    fee: incoming ? null : fee,
    payee: type == 'transfer' ? null : _payee(text, incoming),
    accountDigits: _accountDigits(text),
  );
}

(String, bool)? _kind(String text) {
  if (_refund.hasMatch(text)) return ('deposit', true);
  if (_cashIn.hasMatch(text)) return ('transfer', true);
  if (_cashOut.hasMatch(text)) return ('transfer', false);
  final strong = _strong.firstMatch(text);
  if (strong != null) return strong[1] != null ? ('deposit', true) : ('withdrawal', false);
  return _weak.hasMatch(text) ? ('withdrawal', false) : null;
}

String? _payee(String text, bool incoming) {
  for (final match in (incoming ? _paidFrom : _paidTo).allMatches(text)) {
    var name = match[1]!.trim();
    if (_phone.hasMatch(name)) return name;
    name = name.replaceFirst(RegExp(r'\s+\+?\d{8,}$'), '');
    if (_notAName.hasMatch(name) || !RegExp(r'\p{L}{2}', unicode: true).hasMatch(name)) continue;
    if (_money.hasMatch(name)) continue;
    return name.length > 80 ? name.substring(0, 80).trim() : name;
  }
  return null;
}

String? _accountDigits(String text) {
  final digits = (_masked.firstMatch(text) ?? _named.firstMatch(text))?[1];
  if (digits == null) return null;
  return digits.length > 4 ? digits.substring(digits.length - 4) : digits;
}
