/// Turns an amount as people and banks write it, such as `1,234.50` or `1.234,50`, into a plain decimal.
/// Trailing zero cents are dropped. Returns null for zero or anything that is not an amount.
String? plainAmount(String raw) {
  final text = raw.replaceAll(RegExp(r'[^\d.,]'), '').replaceAll(RegExp(r'^[.,]+|[.,]+$'), '');
  if (text.isEmpty) return null;
  final decimals = RegExp(r'[.,](\d{1,2})$').firstMatch(text);
  final whole = text.substring(0, decimals?.start ?? text.length).replaceAll(RegExp('[.,]'), '').replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final cents = (decimals?.group(1) ?? '').padRight(2, '0');
  final plain = int.parse(cents) == 0 ? whole : '${whole.isEmpty ? '0' : whole}.$cents';
  return (double.tryParse(plain) ?? 0) > 0 ? plain : null;
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

final _isoDate = RegExp(r'\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b');
final _namedDate = RegExp(
  r'\b(\d{1,2})[-/. ]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[-/., ]{0,2}(\d{4}|\d{2})\b',
  caseSensitive: false,
);
final _numericDate = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})\b');

/// The first date written in [text] that is not in the future and is less than a year old.
/// [monthFirst] settles dates such as 03/04/2027, which mean different days in different countries.
DateTime? findDate(String text, {bool monthFirst = false, DateTime? now}) {
  final today = now ?? DateTime.now();

  DateTime? valid(int year, int month, int day) {
    final date = DateTime(year < 100 ? 2000 + year : year, month, day);
    final real = date.month == month && date.day == day;
    return real && !date.isAfter(today) && today.difference(date).inDays < 366 ? date : null;
  }

  for (final match in _isoDate.allMatches(text)) {
    final date = valid(int.parse(match[1]!), int.parse(match[2]!), int.parse(match[3]!));
    if (date != null) return date;
  }
  for (final match in _namedDate.allMatches(text)) {
    final date = valid(int.parse(match[3]!), _months.indexOf(match[2]!.toLowerCase()) + 1, int.parse(match[1]!));
    if (date != null) return date;
  }
  for (final match in _numericDate.allMatches(text)) {
    final (first, second, year) = (int.parse(match[1]!), int.parse(match[2]!), int.parse(match[3]!));
    final (day, month) = monthFirst ? (second, first) : (first, second);
    final date = valid(year, month, day) ?? valid(year, day, month);
    if (date != null) return date;
  }
  return null;
}
