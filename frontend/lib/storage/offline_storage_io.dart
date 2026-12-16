import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class OfflineStorage {
  static bool get isSupported => true;

  static Future<Directory> _getOfflineDir() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final offlineDir = Directory('${baseDir.path}${Platform.pathSeparator}asis_guanipa_offline');
    if (!await offlineDir.exists()) {
      await offlineDir.create(recursive: true);
    }
    return offlineDir;
  }

  static Future<File> _getFile(String key) async {
    final dir = await _getOfflineDir();
    final safeKey = key.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return File('${dir.path}${Platform.pathSeparator}$safeKey.json');
  }

  static Future<void> saveJson(String key, dynamic data) async {
    try {
      final file = await _getFile(key);
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {}
  }

  static Future<dynamic> readJson(String key) async {
    try {
      final file = await _getFile(key);
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      return jsonDecode(content);
    } catch (_) {
      return null;
    }
  }

  static Future<void> remove(String key) async {
    try {
      final file = await _getFile(key);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
