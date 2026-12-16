import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:asis_guanipa_frontend/storage/offline_storage.dart';

class SyncOperation {
  final String id;
  final String tipo; // 'registrar_atencion', 'crear_paciente', 'crear_paciente_rapido', 'conciliar_jornada'
  final String method; // 'POST', 'PUT'
  final String endpoint; // ej: '/atenciones/registrar-completo'
  final Map<String, dynamic> payload;
  final String descripcion;
  final String createdAt;
  int intentos;
  String? ultimoError;

  SyncOperation({
    required this.id,
    required this.tipo,
    required this.method,
    required this.endpoint,
    required this.payload,
    required this.descripcion,
    required this.createdAt,
    this.intentos = 0,
    this.ultimoError,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo': tipo,
        'method': method,
        'endpoint': endpoint,
        'payload': payload,
        'descripcion': descripcion,
        'createdAt': createdAt,
        'intentos': intentos,
        'ultimoError': ultimoError,
      };

  factory SyncOperation.fromJson(Map<String, dynamic> json) => SyncOperation(
        id: json['id']?.toString() ?? '',
        tipo: json['tipo']?.toString() ?? 'desconocido',
        method: json['method']?.toString() ?? 'POST',
        endpoint: json['endpoint']?.toString() ?? '',
        payload: Map<String, dynamic>.from(json['payload'] ?? {}),
        descripcion: json['descripcion']?.toString() ?? 'Operación pendiente',
        createdAt: json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
        intentos: (json['intentos'] as num?)?.toInt() ?? 0,
        ultimoError: json['ultimoError']?.toString(),
      );
}

class OfflineSyncService {
  static const String _queueKey = 'sync_queue';
  static const String cacheOperativosKey = 'cache_operativos';
  static const String cachePacientesKey = 'cache_pacientes';
  static const String cacheLotesVacunasKey = 'cache_lotes_vacunas';
  static const String cacheCentrosKey = 'cache_centros';
  static const String cacheSectoresKey = 'cache_sectores';

  static final List<void Function()> _listeners = [];

  static void addListener(void Function() listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  static void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  static void _notify() {
    for (final l in List<void Function()>.from(_listeners)) {
      try {
        l();
      } catch (_) {}
    }
  }

  static Future<List<SyncOperation>> getQueue() async {
    final raw = await OfflineStorage.readJson(_queueKey);
    if (raw is List) {
      return raw.map((e) => SyncOperation.fromJson(Map<String, dynamic>.from(e))).toList();
    }
    return [];
  }

  static Future<void> _saveQueue(List<SyncOperation> queue) async {
    await OfflineStorage.saveJson(_queueKey, queue.map((e) => e.toJson()).toList());
    _notify();
  }

  static Future<SyncOperation> enqueue({
    required String tipo,
    required String method,
    required String endpoint,
    required Map<String, dynamic> payload,
    required String descripcion,
  }) async {
    final queue = await getQueue();
    final op = SyncOperation(
      id: '${DateTime.now().millisecondsSinceEpoch}_${queue.length}',
      tipo: tipo,
      method: method,
      endpoint: endpoint,
      payload: payload,
      descripcion: descripcion,
      createdAt: DateTime.now().toIso8601String(),
    );
    queue.add(op);
    await _saveQueue(queue);
    return op;
  }

  static Future<void> removeOperation(String id) async {
    final queue = await getQueue();
    queue.removeWhere((op) => op.id == id);
    await _saveQueue(queue);
  }

  static Future<void> clearQueue() async {
    await _saveQueue([]);
  }

  /// Verifica si el servidor backend es alcanzable
  static Future<bool> checkConnectivity(String baseUrl) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/atenciones/centros'))
          .timeout(const Duration(seconds: 4));
      // Cualquier respuesta HTTP (incluso 401/403) significa que hay conexión con el servidor
      return response.statusCode >= 200 && response.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  /// Sincroniza toda la cola pendiente en orden FIFO
  static Future<Map<String, int>> syncAll({
    required String baseUrl,
    required String? token,
  }) async {
    if (token == null || token.isEmpty) {
      return {'synced': 0, 'failed': 0, 'remaining': (await getQueue()).length};
    }

    final queue = await getQueue();
    if (queue.isEmpty) {
      return {'synced': 0, 'failed': 0, 'remaining': 0};
    }

    int synced = 0;
    int failed = 0;
    final List<SyncOperation> remaining = [];

    for (final op in queue) {
      try {
        final uri = Uri.parse('$baseUrl${op.endpoint}');
        final headers = {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        };
        final body = jsonEncode(op.payload);

        late http.Response response;
        if (op.method.toUpperCase() == 'PUT') {
          response = await http.put(uri, headers: headers, body: body).timeout(const Duration(seconds: 15));
        } else {
          response = await http.post(uri, headers: headers, body: body).timeout(const Duration(seconds: 15));
        }

        if (response.statusCode >= 200 && response.statusCode < 300) {
          synced++;
        } else if (response.statusCode >= 400 && response.statusCode < 500) {
          // Error de validación o negocio del servidor
          String msg = 'Error HTTP ${response.statusCode}';
          try {
            final decoded = jsonDecode(response.body);
            if (decoded is Map && decoded['message'] != null) {
              msg = decoded['message'].toString();
            }
          } catch (_) {}
          op.intentos++;
          op.ultimoError = msg;
          remaining.add(op);
          failed++;
        } else {
          op.intentos++;
          op.ultimoError = 'Error del servidor (${response.statusCode})';
          remaining.add(op);
          failed++;
        }
      } catch (e) {
        op.intentos++;
        op.ultimoError = 'Sin conexión: $e';
        remaining.add(op);
        failed++;
      }
    }

    await _saveQueue(remaining);
    return {'synced': synced, 'failed': failed, 'remaining': remaining.length};
  }

  // ─── CACHÉ LOCAL DE CATÁLOGOS Y DATOS ──────────────────────────────────────

  static Future<void> saveCache(String key, dynamic data) async {
    await OfflineStorage.saveJson(key, data);
  }

  static Future<dynamic> readCache(String key) async {
    return await OfflineStorage.readJson(key);
  }

  /// Actualiza localmente el stock bloqueado de una jornada cuando se vacuna offline
  static Future<void> descontarStockJornadaLocal(int idOperativo, List<int> loteIds) async {
    if (loteIds.isEmpty) return;
    final cached = await readCache(cacheOperativosKey);
    if (cached is! Map || cached['data'] is! List) return;

    final List ops = List.from(cached['data']);
    bool changed = false;

    for (var i = 0; i < ops.length; i++) {
      final op = Map<String, dynamic>.from(ops[i]);
      if (op['id_operativo'] == idOperativo && op['stockBloqueado'] is List) {
        final List stList = List.from(op['stockBloqueado']);
        for (var j = 0; j < stList.length; j++) {
          final st = Map<String, dynamic>.from(stList[j]);
          final loteId = (st['id_lote_insumo'] as num?)?.toInt();
          if (loteId != null && loteIds.contains(loteId)) {
            final usada = (st['cantidad_usada'] as num?)?.toInt() ?? 0;
            final rem = (st['cantidad_remanente'] as num?)?.toInt() ?? 0;
            st['cantidad_usada'] = usada + 1;
            st['cantidad_remanente'] = rem > 0 ? rem - 1 : 0;
            stList[j] = st;
            changed = true;
          }
        }
        op['stockBloqueado'] = stList;
        ops[i] = op;
      }
    }

    if (changed) {
      await saveCache(cacheOperativosKey, {'success': true, 'data': ops, 'offline_cached': true});
    }
  }

  /// Agrega un paciente creado offline a la caché local para poder buscarlo de inmediato
  static Future<void> agregarPacienteCacheLocal(Map<String, dynamic> pacienteData) async {
    final cached = await readCache(cachePacientesKey);
    List pacientes = [];
    if (cached is Map && cached['data'] is List) {
      pacientes = List.from(cached['data']);
    }
    pacientes.insert(0, pacienteData);
    await saveCache(cachePacientesKey, {'success': true, 'data': pacientes, 'offline_cached': true});
  }

  /// Busca pacientes en la caché local por cédula o nombre
  static Future<List<Map<String, dynamic>>> buscarPacientesLocal(String query) async {
    final cached = await readCache(cachePacientesKey);
    if (cached is! Map || cached['data'] is! List) return [];
    final q = query.trim().toLowerCase();
    final List list = cached['data'];
    if (q.isEmpty) {
      return list.take(50).map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return list
        .where((e) {
          final map = e is Map ? e : {};
          final cedula = (map['cedula'] ?? '').toString().toLowerCase();
          final nombre = (map['nombre'] ?? map['nombre1'] ?? '').toString().toLowerCase();
          final apellido = (map['apellido'] ?? map['apellido1'] ?? '').toString().toLowerCase();
          return cedula.contains(q) || nombre.contains(q) || apellido.contains(q);
        })
        .take(50)
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
}
