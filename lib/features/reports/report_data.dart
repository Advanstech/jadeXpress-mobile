import '../../core/api_client.dart';

/// Normalizes a reporting payload into a list of rows. Endpoints answer either
/// a bare array (`reporting/*`, `stock-intelligence/*`) or a paginated
/// `{ data, meta }` envelope (`eod`, `expenses`, `suppliers/*`).
List<Map<String, dynamic>> reportRows(dynamic raw) {
  if (raw is List) {
    return raw
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }
  if (raw is Map) {
    final data = raw['data'];
    if (data is List) {
      return data
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    }
  }
  return const [];
}

Map<String, dynamic> reportMap(dynamic raw) {
  if (raw is Map) {
    final data = raw['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return Map<String, dynamic>.from(raw);
  }
  return const {};
}

int? reportMetaTotal(dynamic raw) {
  if (raw is Map) {
    final meta = raw['meta'];
    if (meta is Map) {
      final total = meta['total'];
      if (total is num) return total.toInt();
    }
  }
  return null;
}

/// `YYYY-MM-DD` in local time — the format Postgres `::date` casts expect on
/// `inventory/reports/daily`.
String dayStamp(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Parses a date or timestamp from the API into a local calendar day.
DateTime? reportDate(dynamic value) {
  if (value == null) return null;
  final raw = '$value'.trim();
  if (raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return null;
  final local = parsed.isUtc ? parsed.toLocal() : parsed;
  return DateTime(local.year, local.month, local.day);
}

/// True when [value] falls inside the inclusive calendar-day window.
bool withinPeriod(dynamic value, DateTime? from, DateTime? to) {
  final day = reportDate(value);
  if (day == null) return false;
  if (from != null && day.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (to != null && day.isAfter(DateTime(to.year, to.month, to.day))) {
    return false;
  }
  return true;
}

/// Walks a paginated endpoint until every row is collected (bounded so a
/// misbehaving `meta.total` can never spin forever).
Future<List<Map<String, dynamic>>> fetchPagedRows(
  ApiClient api,
  String path,
  Map<String, dynamic> query, {
  int pageSize = 100,
  int maxPages = 12,
}) async {
  final all = <Map<String, dynamic>>[];
  for (var page = 1; page <= maxPages; page++) {
    final raw = await api.get(
      path,
      query: {...query, 'page': page, 'limit': pageSize},
    );
    final rows = reportRows(raw);
    all.addAll(rows);
    final total = reportMetaTotal(raw);
    if (rows.isEmpty) break;
    if (total != null) {
      if (all.length >= total) break;
    } else if (rows.length < pageSize) {
      break;
    }
  }
  return all;
}
