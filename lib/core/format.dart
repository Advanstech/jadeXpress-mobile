import 'package:intl/intl.dart';

final _money = NumberFormat.currency(
  locale: 'en_GH',
  symbol: 'GH₵',
  decimalDigits: 2,
);
final _day = DateFormat('dd MMM yyyy');
final _shortDay = DateFormat('EEE dd MMM');
final _dayTime = DateFormat('dd MMM · HH:mm');

/// All amounts cross the API as integer pesewas.
String money(num? pesewas) {
  if (pesewas == null) return '—';
  return _money.format(pesewas / 100);
}

const _compactUnits = ['K', 'M', 'B', 'T'];

/// Compact cedi formatting (e.g. `GH₵854.2K`, `GH₵1.3M`, `GH₵500M`) for
/// figures that would otherwise be too wide to read on a phone.
///
/// Tiers are thousands (K), millions (M), billions (B) and trillions (T). One
/// decimal is kept and a trailing `.0` is dropped, so 500,000 reads `GH₵500K`.
/// Anything under GH₵1,000 keeps full precision because there is nothing worth
/// shortening, and a value that rounds up to `1000` climbs a tier instead of
/// reading `GH₵1000K`.
String compactMoney(num? pesewas) {
  if (pesewas == null) return '—';
  final cedis = pesewas / 100;
  final abs = cedis.abs();
  if (abs < 1000) return _money.format(cedis);

  var value = abs;
  var unit = -1;
  while (value >= 1000 && unit < _compactUnits.length - 1) {
    value /= 1000;
    unit++;
  }
  var digits = value.toStringAsFixed(1);
  if (digits == '1000.0' && unit < _compactUnits.length - 1) {
    unit++;
    digits = '1';
  }
  final trimmed = digits.endsWith('.0')
      ? digits.substring(0, digits.length - 2)
      : digits;
  final sign = cedis < 0 ? '-' : '';
  return '${sign}GH₵$trimmed${_compactUnits[unit]}';
}

String dayLabel(dynamic iso) {
  final parsed = _parse(iso);
  return parsed == null ? '—' : _day.format(parsed);
}

String shortDayLabel(dynamic iso) {
  final parsed = _parse(iso);
  return parsed == null ? '—' : _shortDay.format(parsed);
}

String dateTimeLabel(dynamic iso) {
  final parsed = _parse(iso);
  return parsed == null ? '—' : _dayTime.format(parsed);
}

DateTime? _parse(dynamic iso) {
  if (iso is! String || iso.isEmpty) return null;
  return DateTime.tryParse(iso)?.toLocal();
}

/// First non-null numeric value from a loosely-typed API row.
num? pickAmount(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key];
    if (value is num) return value;
    if (value is String) {
      final parsed = num.tryParse(value);
      if (parsed != null) return parsed;
    }
  }
  return null;
}

String? pickString(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key];
    if (value is String && value.isNotEmpty) return value;
  }
  return null;
}
