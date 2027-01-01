import 'dart:convert';

class AuthoringOutput {
  static String redact(String text) =>
      text.replaceAll(RegExp(r'Bearer\s+[^\s"\x27,;<>]+', caseSensitive: false), 'Bearer [REDACTED]').replaceAllMapped(
          RegExp(r'(authorization|cookie|set-cookie|pairingToken|access_token|token)\s*[:=]\s*([^\r\n]+)',
              caseSensitive: false),
          (m) => '${m[1]}=[REDACTED]');
  static dynamic safe(dynamic value, [int depth = 0]) {
    if (depth > 24) return '[TRUNCATED_DEPTH]';
    if (value is String) {
      final s = redact(value);
      return s.length > 8192 ? '${s.substring(0, 8192)}[TRUNCATED]' : s;
    }
    if (value is Map) {
      return {
        for (final e in value.entries)
          '${e.key}':
              RegExp(r'^(authorization|cookie|set-cookie|pairingToken|token|access_token)$', caseSensitive: false)
                      .hasMatch('${e.key}')
                  ? '[REDACTED]'
                  : safe(e.value, depth + 1)
      };
    }
    if (value is List) return value.take(200).map((v) => safe(v, depth + 1)).toList();
    return value;
  }

  /// 归一化 items 投影字段列表；非法或空列表返回 null（不投影）
  static List<String>? normalizeFields(dynamic raw) {
    if (raw is! List) return null;
    final fields = raw
        .map((e) => e == null ? '' : e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return fields.isEmpty ? null : fields;
  }

  /// 按 fields / maxItems 投影 items 列表，避免大字段触发整块 OUTPUT_BUDGET 省略
  static dynamic projectItems(dynamic items,
      {List<String>? fields, int? maxItems}) {
    if (items is! List) return items;
    var list = items;
    if (maxItems != null && maxItems > 0 && list.length > maxItems) {
      list = list.take(maxItems).toList();
    }
    if (fields != null && fields.isNotEmpty) {
      list = list.map((it) {
        if (it is! Map) return it;
        final mapped = <String, dynamic>{};
        for (final f in fields) {
          if (it.containsKey(f)) mapped[f] = it[f];
        }
        return mapped;
      }).toList();
    }
    return list;
  }

  static Map<String, dynamic> bounded(Map<String, dynamic> raw,
      {List<String>? fields, int? maxItems}) {
    final projected = Map<String, dynamic>.from(raw);
    if (fields != null || maxItems != null) {
      if (projected['items'] is List) {
        projected['items'] = projectItems(projected['items'],
            fields: fields, maxItems: maxItems);
      }
      if (projected['cases'] is List) {
        projected['cases'] = (projected['cases'] as List).map((c) {
          if (c is Map && c['items'] is List) {
            return {
              ...c,
              'items': projectItems(c['items'],
                  fields: fields, maxItems: maxItems)
            };
          }
          return c;
        }).toList();
      }
    }
    final out = Map<String, dynamic>.from(safe(projected) as Map);
    var length = utf8.encode(jsonEncode(out)).length;
    if (length <= 65536) return {...out, if (jsonEncode(out) != jsonEncode(raw)) 'truncatedOrRedacted': true};
    for (final key in ['data', 'items', 'logs', 'cases']) {
      if (out[key] is List) out[key] = (out[key] as List).take(key == 'cases' ? 8 : 10).map((v) => safe(v)).toList();
      length = utf8.encode(jsonEncode(out)).length;
      if (length <= 60000) break;
    }
    if (utf8.encode(jsonEncode(out)).length > 60000) {
      for (final key in ['data', 'items', 'logs', 'cases']) {
        if (out.containsKey(key)) out[key] = {'omitted': true, 'reason': 'OUTPUT_BUDGET'};
      }
    }
    return {...out, 'truncated': true, 'outputLimitBytes': 65536};
  }
}
