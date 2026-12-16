import 'dart:convert';

class OfflineStorage {
  static final Map<String, String> _memoryFallback = {};

  static Future<void> saveJson(String key, dynamic data) async {
    _memoryFallback[key] = jsonEncode(data);
  }

  static Future<dynamic> readJson(String key) async {
    final raw = _memoryFallback[key];
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<void> remove(String key) async {
    _memoryFallback.remove(key);
  }

  static bool get isSupported => false;
}
