import 'dart:async';
import 'package:flutter/material.dart';
import 'package:asis_guanipa_frontend/services/api_service.dart';
import 'package:asis_guanipa_frontend/services/offline_sync_service.dart';
import 'package:asis_guanipa_frontend/storage/jwt_token.dart';

class SyncProvider extends ChangeNotifier {
  bool _isOnline = true;
  bool _isSyncing = false;
  List<SyncOperation> _queue = [];
  DateTime? _lastSyncTime;
  String? _lastSyncMessage;
  Timer? _timer;

  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  List<SyncOperation> get queue => _queue;
  int get pendingCount => _queue.length;
  DateTime? get lastSyncTime => _lastSyncTime;
  String? get lastSyncMessage => _lastSyncMessage;

  SyncProvider() {
    OfflineSyncService.addListener(_onQueueChanged);
    _init();
  }

  Future<void> _init() async {
    await refreshQueue();
    await checkAndAutoSync();
    // Verificar conectividad y sincronizar cada 20 segundos
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      checkAndAutoSync();
    });
  }

  void _onQueueChanged() {
    refreshQueue();
  }

  Future<void> refreshQueue() async {
    _queue = await OfflineSyncService.getQueue();
    notifyListeners();
  }

  Future<void> checkAndAutoSync() async {
    final online = await OfflineSyncService.checkConnectivity(ApiService.baseUrl);
    final changed = _isOnline != online;
    _isOnline = online;
    if (changed) {
      notifyListeners();
    }

    if (online && _queue.isNotEmpty && !_isSyncing) {
      await syncNow();
    }
  }

  Future<Map<String, int>> syncNow() async {
    if (_isSyncing) {
      return {'synced': 0, 'failed': 0, 'remaining': _queue.length};
    }

    _isSyncing = true;
    notifyListeners();

    try {
      final online = await OfflineSyncService.checkConnectivity(ApiService.baseUrl);
      _isOnline = online;
      if (!online) {
        _lastSyncMessage = 'Sin conexión al servidor';
        return {'synced': 0, 'failed': 0, 'remaining': _queue.length};
      }

      final token = await getToken();
      final result = await OfflineSyncService.syncAll(
        baseUrl: ApiService.baseUrl,
        token: token,
      );

      await refreshQueue();
      _lastSyncTime = DateTime.now();

      final synced = result['synced'] ?? 0;
      final failed = result['failed'] ?? 0;
      if (synced > 0 && failed == 0) {
        _lastSyncMessage = '$synced registro(s) sincronizado(s)';
      } else if (synced > 0 && failed > 0) {
        _lastSyncMessage = '$synced sincronizado(s), $failed con error';
      } else if (failed > 0) {
        _lastSyncMessage = '$failed registro(s) con error al sincronizar';
      }

      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> removeOperation(String id) async {
    await OfflineSyncService.removeOperation(id);
    await refreshQueue();
  }

  @override
  void dispose() {
    _timer?.cancel();
    OfflineSyncService.removeListener(_onQueueChanged);
    super.dispose();
  }
}
