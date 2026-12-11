import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Moves all locally stored app data (settings, saved game, match history)
/// between devices as one JSON document.
class AppDataTransfer {
  static const format = 'stone-and-banner-data';
  static const version = 1;

  static String export(SharedPreferences prefs) {
    final data = <String, Object?>{};
    for (final key in prefs.getKeys()) {
      final value = prefs.get(key);
      if (value is String) {
        data[key] = {'t': 's', 'v': value};
      } else if (value is bool) {
        data[key] = {'t': 'b', 'v': value};
      } else if (value is int) {
        data[key] = {'t': 'i', 'v': value};
      } else if (value is double) {
        data[key] = {'t': 'd', 'v': value};
      } else if (value is List) {
        data[key] = {'t': 'l', 'v': value.cast<String>()};
      }
    }
    return jsonEncode({'format': format, 'version': version, 'data': data});
  }

  /// Replaces all stored data with [raw]. Throws [FormatException] if [raw]
  /// is not a valid export; nothing is changed in that case.
  static Future<int> import(SharedPreferences prefs, String raw) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Not a Stone & Banner data file.');
    }
    if (decoded is! Map ||
        decoded['format'] != format ||
        decoded['version'] != version ||
        decoded['data'] is! Map) {
      throw const FormatException('Not a Stone & Banner data file.');
    }
    final entries = <String, Object>{};
    for (final entry in (decoded['data'] as Map).entries) {
      final item = entry.value;
      if (entry.key is! String || item is! Map) {
        throw const FormatException('Data file is corrupt.');
      }
      final value = item['v'];
      final ok = switch (item['t']) {
        's' => value is String,
        'b' => value is bool,
        'i' => value is int,
        'd' => value is num,
        'l' => value is List && value.every((e) => e is String),
        _ => false,
      };
      if (!ok) throw const FormatException('Data file is corrupt.');
      entries[entry.key as String] = item['t'] == 'd'
          ? (value as num).toDouble()
          : item['t'] == 'l'
          ? (value as List).cast<String>()
          : value as Object;
    }
    await prefs.clear();
    for (final entry in entries.entries) {
      final v = entry.value;
      final ok = switch (v) {
        String() => await prefs.setString(entry.key, v),
        bool() => await prefs.setBool(entry.key, v),
        int() => await prefs.setInt(entry.key, v),
        double() => await prefs.setDouble(entry.key, v),
        List<String>() => await prefs.setStringList(entry.key, v),
        _ => false,
      };
      if (!ok) throw const FormatException('Could not store imported data.');
    }
    return entries.length;
  }
}
