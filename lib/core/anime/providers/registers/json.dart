import 'dart:convert';

import 'package:eira_dart/eira_dart.dart';

class JsonRegisters {
  static final _parse = RegExp(
    r"(?:(\w+)\s*:\s*)?JSON\.parse\(\s*'((?:\\.|[^'\\])*)'\s*\)",
  );

  static String? _text(Object? value) => value == null
      ? null
      : value is String
      ? value
      : jsonEncode(value);

  static Map<String, String> _fields(Map row) => {
    for (final entry in row.entries)
      if (entry.value != null) entry.key as String: _text(entry.value)!,
  };

  static void register(EiraRuntime runtime) {
    runtime.registerSync('provins.json.embeddedJson', (args) {
      final field = args[1] as String;
      for (final match in _parse.allMatches(args.first as String)) {
        if (field.isNotEmpty && field != match[1]) continue;
        final body = match[2]!.replaceAll(r"\'", "'");
        // Decode the outer string only for Unicode-escaped JSON delimiters.
        if (body.contains(r'\u0022') && !body.contains('"')) {
          return jsonDecode('"$body"') as String;
        }
        return body;
      }
      return null;
    });
    runtime.registerSync(
      'provins.json.jsonRows',
      (args) => (jsonDecode(args.single as String) as List)
          .whereType<Map>()
          .map(_fields)
          .toList(),
    );
    runtime.registerSync(
      'provins.json.jsonObject',
      (args) => _fields(jsonDecode(args.single as String) as Map),
    );
    runtime.registerSync('provins.json.jsonField', (args) {
      final data = jsonDecode(args.first as String);
      final key = args[1] as String;
      if (data is Map) return _text(data[key]);
      final index = int.tryParse(key);
      if (data is List && index != null && index >= 0 && index < data.length) {
        return _text(data[index]);
      }
      return null;
    });
  }
}
