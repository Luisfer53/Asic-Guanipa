import 'dart:convert';

class OfflineStorage {
  static Future<void> saveJson(String key, dynamic data) async {}

  static Future<dynamic> readJson(String key) async => null;

  static Future<void> remove(String key) async {}

  static bool get isSupported => false;

  static String encode(dynamic data) => jsonEncode(data);
  static dynamic decode(String raw) => jsonDecode(raw);
}
