import 'dart:convert';
import 'package:asis_guanipa_frontend/storage/jwt_token.dart';
import 'package:asis_guanipa_frontend/services/offline_sync_service.dart';
import 'package:http/http.dart' as http;
import '../response/login_response.dart';
import '../response/profile_response.dart';
import '../models/paciente.dart';

import 'package:flutter/foundation.dart';
// ignore: avoid_web_libraries_in_flutter
class ApiService {
  /// URL del túnel Cloudflare (se actualiza con la URL actual del túnel).
  /// Para Android: se usa la misma URL pública del túnel para que funcione
  /// desde cualquier IP fuera de la red local.
  static const String _tunnelUrl = String.fromEnvironment(
    'SERVER_URL',
    defaultValue: 'http://localhost:3000/api',
  );

  // URL obtenida en tiempo de ejecución desde el servidor (/config)
  static String? _runtimeServerUrl;

  // URL personalizada guardada por el usuario en el dispositivo
  static String? _customStoredUrl;
  static const String _storageKey = 'custom_server_url';

  /// Carga la configuración inicial desde el almacenamiento y consulta el servidor
  static Future<void> initialize() async {
    try {
      _customStoredUrl = await getCustomServerUrl();

      final current = baseUrl;
      final base = getBaseUrlWithoutApi(current);
      final uri = Uri.parse('$base/config');

      final response = await http.get(uri).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        final srv = data['server_url'] as String?;
        if (srv != null && srv.isNotEmpty) {
          _runtimeServerUrl = srv;
        }
      }
    } catch (_) {
      // Silenciar errores: se usará la URL guardada o por defecto
    }
  }

  /// Limpia la URL de api para obtener el host base
  static String getBaseUrlWithoutApi(String url) {
    return url.replaceAll(RegExp(r'/api/?$'), '');
  }

  /// Formatea e inteligentemente limpia cualquier URL pegada por el usuario
  static String formatCleanServerUrl(String rawUrl) {
    String text = rawUrl.trim();
    if (text.isEmpty) return text;

    final match = RegExp(r'https?://[a-zA-Z0-9\.\-]+(:\d+)?', caseSensitive: false).firstMatch(text);
    if (match != null) {
      String baseDomain = match.group(0)!;
      return '$baseDomain/api';
    }

    text = text.replaceAll(RegExp(r'/+$'), '');
    text = text.replaceAll(RegExp(r'/api$'), '');
    text = text.replaceAll(RegExp(r'/app.*$'), '');
    text = text.replaceAll(RegExp(r'/downloads.*$'), '');

    if (!text.startsWith('http://') && !text.startsWith('https://')) {
      text = 'https://$text';
    }
    return '$text/api';
  }

  /// Guarda una nueva URL introducida manualmente por el usuario
  static Future<bool> setCustomServerUrl(String rawUrl) async {
    final cleanUrl = formatCleanServerUrl(rawUrl);

    try {
      if (!kIsWeb) {
        await secureStorage.write(key: _storageKey, value: cleanUrl);
      }
      _customStoredUrl = cleanUrl;
      return true;
    } catch (e) {
      debugPrint('Error guardando URL personalizada: $e');
      return false;
    }
  }

  /// Obtiene la URL guardada previamente
  static Future<String?> getCustomServerUrl() async {
    if (kIsWeb) return _customStoredUrl;
    try {
      return await secureStorage.read(key: _storageKey);
    } catch (e) {
      return null;
    }
  }

  /// Restablece la URL a la configuración original de fábrica
  static Future<void> resetCustomServerUrl() async {
    _customStoredUrl = null;
    _runtimeServerUrl = null;
    if (!kIsWeb) {
      try {
        await secureStorage.delete(key: _storageKey);
      } catch (_) {}
    }
  }

  /// Prueba si un servidor responde correctamente
  static Future<bool> testConnection([String? testUrl]) async {
    try {
      final target = testUrl ?? baseUrl;
      String clean = target.trim();
      if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
        clean = 'https://$clean';
      }
      final base = getBaseUrlWithoutApi(clean);
      final response = await http
          .get(Uri.parse('$base/config'))
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static String get baseUrl {
    if (_customStoredUrl != null && _customStoredUrl!.isNotEmpty) {
      return _customStoredUrl!;
    }

    if (kIsWeb) {
      try {
        final origin = Uri.base.origin;
        if (origin.isNotEmpty && !origin.startsWith('file:') && !origin.contains(':0')) {
          // Si estamos en un puerto local dev de Flutter (ej. 50000+), redirigir al backend local en 3000
          if (origin.contains('localhost:') || origin.contains('127.0.0.1:')) {
            final portMatch = RegExp(r':(\d+)$').firstMatch(origin);
            final port = portMatch != null ? int.tryParse(portMatch.group(1)!) : null;
            if (port != null && port != 3000 && port > 1024) {
              return 'http://localhost:3000/api';
            }
          }
          return '$origin/api';
        }
      } catch (_) {}
    }

    if (_runtimeServerUrl != null && _runtimeServerUrl!.isNotEmpty) {
      return _runtimeServerUrl!;
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      return _tunnelUrl;
    }
    return 'http://localhost:3000/api';
  }

  static const Map<String, String> headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  // Obtnener el token de JWT
  Future<ProfileResponse> currentProfile(String? token) async {
    token = token ?? await getToken();
    http.Response response;

    try {
      response = await http.get(
        Uri.parse('$baseUrl/auth/profile'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
    } catch (e) {
      return ProfileResponse.fromJson({
        'success': false,
        'message': 'Error de conexión, intente nuevamente',
        'data': null,
      });
    }

    if (response.statusCode == 401) {
      return ProfileResponse.fromJson({
        'success': false,
        'message': 'Token inválido o expirado',
      });
    }

    final Map<String, dynamic> responseData = json.decode(response.body);
    return ProfileResponse.fromJson(responseData);
  }

  // Enviar enlace de recuperación de contraseña
  Future<Map<String, dynamic>> sendPasswordResetLink(String email) async {
    http.Response response;

    try {
      response = await http.post(
        Uri.parse('$baseUrl/auth/forgot-password'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'email': email}),
      );
    } catch (e) {
      return {
        'success': false,
        'message': 'Error de conexión, intente nuevamente',
      };
    }

    if (response.statusCode != 200) {
      return {
        'success': false,
        'message':
            'Error al enviar el enlace de recuperación, si el problema persiste contacte al administrador',
      };
    }

    return {'success': true, 'message': 'Enlace enviado correctamente'};
  }

  // Restablecer contraseña con token
  Future<Map<String, dynamic>> resetPassword({
    required String token,
    required String password,
    required String confirmPassword,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/reset-password'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'token': token,
          'password': password,
          'password_confirmation': confirmPassword,
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return {
          'success': true,
          'message': 'Contraseña actualizada correctamente',
          'token': data['token'], // Si tu API devuelve un token
        };
      } else {
        return {
          'success': false,
          'message':
              json.decode(response.body)['message'] ??
              'Error al restablecer contraseña',
        };
      }
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Verificar token de recuperación
  Future<Map<String, dynamic>> verifyResetToken(String token) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/auth/verify-reset-token/$token'),
      );

      if (response.statusCode == 200) {
        return {'success': true, 'valid': true};
      } else {
        return {
          'success': false,
          'valid': false,
          'message': 'Token inválido o expirado',
        };
      }
    } catch (e) {
      return {'success': false, 'valid': false, 'message': 'Error de conexión'};
    }
  }

  Future<LoginResponse> login(String usernameOrEmail, String password) async {
    http.Response? response;
    try {
      final url = Uri.parse('$baseUrl/auth/login');
      response = await http.post(
        url,
        headers: headers,
        body: json.encode({
          'login': usernameOrEmail,
          'username': usernameOrEmail,
          'email': usernameOrEmail,
          'password': password,
        }),
      );
    } catch (e) {
      return LoginResponse.fromJson({
        'success': false,
        'message': 'Error de conexión',
        'data': null,
      });
    }

    if (response.statusCode == 401) {
      return LoginResponse.fromJson({
        'success': false,
        'message': 'Usuario o contraseña incorrecta',
        'data': null,
      });
    }

    final Map<String, dynamic> responseData = json.decode(response.body);
    return LoginResponse.fromJson(responseData);
  }

  Future<PacienteResponse> getPacientes({
    int page = 1,
    String? cedula,
    String? fecha,
    String? search,
  }) async {
    final token = await getToken();
    if (token == null) {
      return PacienteResponse.fromJson({'success': false, 'data': []});
    }

    try {
      final queryParams = <String, String>{
        'page': page.toString(),
        'limit': '100',
      };
      if (cedula != null && cedula.isNotEmpty) {
        queryParams['cedula'] = cedula;
      }
      if (fecha != null && fecha.isNotEmpty) {
        queryParams['fecha'] = fecha;
      }
      if (search != null && search.isNotEmpty) {
        queryParams['search'] = search;
      }

      final uri = Uri.parse(
        '$baseUrl/pacientes/listado',
      ).replace(queryParameters: queryParams);

      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode == 401) {
        return PacienteResponse.fromJson({'success': false, 'data': []});
      }

      final Map<String, dynamic> responseData = json.decode(response.body);
      return PacienteResponse.fromJson(responseData);
    } catch (e) {
      return PacienteResponse.fromJson({'success': false, 'data': []});
    }
  }

  Future<Map<String, dynamic>> crearPaciente({
    required String nombre,
    String? nombre2,
    required String apellido,
    String? apellido2,
    required String cedula,
    required String fechaNacimiento,
    required String sexo,
    String? estadoCivil,
    String? ocupacion,
    String? telefono,
    String? correo,
    // Dirección separada por campos
    String? calle,
    String? numeroCasa,
    String? puntoReferencia,
    String? sector,
    // Dirección como string (legado)
    String? direccion,
    // Representante
    String? nombreRepresentante,
    String? nombre2Representante,
    String? apellidoRepresentante,
    String? apellido2Representante,
    String? cedulaRepresentante,
    String? sexoRepresentante,
    String? estadoCivilRepresentante,
    String? ocupacionRepresentante,
    String? telefonoRepresentante,
    String? parentescoRepresentante,
    // Datos clínicos
    String? tipoSangre,
    double? peso,
    String? alergias,
    String? enfermedadesCronicas,
    String? vacunas,
    String? discapacidad,
    String? antecedentesFamiliares,
    // Foráneo / Procedencia
    bool esForaneo = false,
    String? municipioProcedencia,
    String? estadoProcedencia,
    String? paisProcedencia,
  }) async {
    final token = await getToken();
    if (token == null) {
      return {
        'success': false,
        'message': 'No se encontró el token de autenticación',
      };
    }

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/pacientes'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'nombre1': nombre,
          'nombre2': nombre2,
          'apellido1': apellido,
          'apellido2': apellido2,
          'cedula_identidad': cedula.isNotEmpty ? cedula : null,
          'fecha_nacimiento': fechaNacimiento,
          'sexo': sexo,
          'estado_civil': estadoCivil,
          'ocupacion': ocupacion,
          'telefono': telefono,
          'correo': correo,
          // Dirección como campos separados
          'calle': calle,
          'numero_casa': numeroCasa,
          'punto_referencia': puntoReferencia,
          'sector': sector,
          'direccion': direccion,
          // Representante
          'nombre1_rep': nombreRepresentante,
          'nombre2_rep': nombre2Representante,
          'apellido1_rep': apellidoRepresentante,
          'apellido2_rep': apellido2Representante,
          'cedula_representante': cedulaRepresentante,
          'sexo_rep': sexoRepresentante,
          'estado_civil_rep': estadoCivilRepresentante,
          'ocupacion_rep': ocupacionRepresentante,
          'telefono_representante': telefonoRepresentante,
          'parentesco_representante': parentescoRepresentante,
          // Clínicos
          'tipo_sangre': tipoSangre,
          'peso': peso,
          'alergias': alergias,
          'enfermedades_cronicas': enfermedadesCronicas,
          'vacunas': vacunas,
          'discapacidad': discapacidad,
          'antecedentes_familiares': antecedentesFamiliares,
          'es_foraneo': esForaneo,
          'municipio_procedencia': municipioProcedencia,
          'estado_procedencia': estadoProcedencia,
          'pais_procedencia': paisProcedencia,
        }),
      );

      final Map<String, dynamic> responseData = json.decode(response.body);

      if (response.statusCode == 201 || response.statusCode == 200) {
        return {
          'success': true,
          'message':
              responseData['message'] ?? 'Paciente registrado exitosamente',
          'data': responseData['data'],
        };
      } else {
        return {
          'success': false,
          'message': responseData['message'] ?? 'Error al registrar paciente',
        };
      }
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }


  // === MÉTODOS DE INVENTARIO ===

  // Obtener inventario (lotes de insumos con stock y alertas)
  Future<Map<String, dynamic>> getInventario() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/inventario'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener inventario'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Registrar artículo médico
  Future<Map<String, dynamic>> registrarArticulo(
    String nombreArticulo,
    String unidadMedida, {
    String tipo = 'Insumo',
    String? descripcion,
    int? stockMinimoAlerta,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/inventario/articulos'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'nombre_articulo': nombreArticulo,
          'unidad_medida': unidadMedida,
          'tipo': tipo,
          'descripcion': descripcion,
          'stock_minimo_alerta': stockMinimoAlerta,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Actualizar artículo médico
  Future<Map<String, dynamic>> actualizarArticulo({
    required int id,
    required String nombreArticulo,
    required String unidadMedida,
    String tipo = 'Insumo',
    String? descripcion,
    int? stockMinimoAlerta,
  }) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/inventario/articulos/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'nombre_articulo': nombreArticulo,
          'unidad_medida': unidadMedida,
          'tipo': tipo,
          'descripcion': descripcion,
          'stock_minimo_alerta': stockMinimoAlerta,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Obtener historial completo del paciente por cédula o ID
  Future<Map<String, dynamic>> getHistorialPaciente(String cedula) async {
    final token = await getToken();
    try {
      final clean = Uri.encodeComponent(cedula.trim());
      final response = await http.get(
        Uri.parse('$baseUrl/pacientes/$clean/historial'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener historial (${response.statusCode})'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Alias: obtener historial por ID numérico del paciente
  Future<Map<String, dynamic>> getHistorialPacienteById(String pacienteId) =>
      getHistorialPaciente(pacienteId);

  // ── Carga histórica de carnet de vacunación ──────────────────────────────
  /// Registra vacunas aplicadas en otro establecimiento o fecha anterior,
  /// SIN descontar stock del inventario. Fuente: 'historico'.
  ///
  /// [idPaciente]: ID del paciente en el sistema
  /// [vacunas]: lista de vacunas a registrar, cada una con:
  ///   - nombre_vacuna (String): nombre del catálogo PAI
  ///   - nombre_vacuna_libre (String, opcional): texto libre si no está en catálogo
  ///   - dosis_aplicada (String): "1ra Dosis", "2da Dosis", "Refuerzo", etc.
  ///   - fecha_aplicacion (String YYYY-MM-DD): fecha de aplicación
  ///   - establecimiento_origen (String): nombre del establecimiento
  Future<Map<String, dynamic>> cargarCarnetHistorico({
    required int idPaciente,
    required List<Map<String, dynamic>> vacunas,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/atenciones/cargar-carnet-historico'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'id_paciente': idPaciente,
          'vacunas': vacunas,
        }),
      );
      final body = json.decode(response.body);
      if (body is Map<String, dynamic>) return body;
      return {'success': false, 'message': 'Respuesta inesperada del servidor'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Eliminar artículo médico
  Future<Map<String, dynamic>> eliminarArticulo(int id) async {
    final token = await getToken();
    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/inventario/articulos/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Registrar lote de insumo
  Future<Map<String, dynamic>> registrarLote({
    required int idArticulo,
    required String numeroLote,
    required int stockActual,
    required String fechaVencimiento,
    int? idProveedor,
    int? idCentro,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/inventario/lotes'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'id_articulo': idArticulo,
          'numero_lote': numeroLote,
          'stock_actual': stockActual,
          'fecha_vencimiento': fechaVencimiento,
          if (idProveedor != null) 'id_proveedor': idProveedor,
          if (idCentro != null) 'id_centro': idCentro,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Actualizar lote de insumo
  Future<Map<String, dynamic>> actualizarLote({
    required int id,
    int? idArticulo,
    required String numeroLote,
    required int stockActual,
    required String fechaVencimiento,
    int? idProveedor,
    int? idCentro,
  }) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/inventario/lotes/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          if (idArticulo != null) 'id_articulo': idArticulo,
          'numero_lote': numeroLote,
          'stock_actual': stockActual,
          'fecha_vencimiento': fechaVencimiento,
          'id_proveedor': idProveedor,
          'id_centro': idCentro,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Eliminar lote de insumo
  Future<Map<String, dynamic>> eliminarLote(int id) async {
    final token = await getToken();
    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/inventario/lotes/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Registrar nuevo proveedor
  Future<Map<String, dynamic>> registrarProveedor({
    required String nombreProveedor,
    String? rif,
    String? telefono,
    String? direccion,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/inventario/proveedores'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'nombre_proveedor': nombreProveedor,
          'rif': rif,
          'telefono': telefono,
          'direccion': direccion,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Obtener proveedores
  Future<Map<String, dynamic>> getProveedores() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/inventario/proveedores'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener proveedores'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Obtener centros de salud
  Future<Map<String, dynamic>> getCentros() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/atenciones/centros'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener centros'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Obtener sectores de San José de Guanipa (68 sectores)
  Future<Map<String, dynamic>> getSectores() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/atenciones/sectores'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener sectores'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Crear sector
  Future<Map<String, dynamic>> crearSector(String nombreSector) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/atenciones/sectores'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({'nombre_sector': nombreSector}),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }



  // Listar artículos médicos
  Future<Map<String, dynamic>> getArticulos() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/inventario/articulos'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener artículos'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // === ESQUEMAS DE DOSIFICACIÓN ===

  Future<Map<String, dynamic>> getEsquemas() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/inventario/esquemas'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener esquemas de dosificación'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> crearEsquema({
    required int idArticulo,
    required String numeroDosis,
    int? intervaloDiasPrevio,
    int? edadMinimaMeses,
    int? edadMaximaMeses,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/inventario/esquemas'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'id_articulo': idArticulo,
          'numero_dosis': numeroDosis,
          'intervalo_dias_previo': intervaloDiasPrevio,
          'edad_minima_meses': edadMinimaMeses,
          'edad_maxima_meses': edadMaximaMeses,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> actualizarEsquema({
    required int id,
    required String numeroDosis,
    int? intervaloDiasPrevio,
    int? edadMinimaMeses,
    int? edadMaximaMeses,
  }) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/inventario/esquemas/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'numero_dosis': numeroDosis,
          'intervalo_dias_previo': intervaloDiasPrevio,
          'edad_minima_meses': edadMinimaMeses,
          'edad_maxima_meses': edadMaximaMeses,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> eliminarEsquema(int id) async {
    final token = await getToken();
    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/inventario/esquemas/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // === MÉTODOS DE ATENCIONES / JORNADAS ===

  // Registrar atención completa (Hoja de campo)
  Future<Map<String, dynamic>> registrarAtencionCompleta({
    required Map<String, dynamic> paciente,
    required Map<String, dynamic> atencion,
    required List<Map<String, dynamic>> consumos,
    List<Map<String, dynamic>>? vacunaciones,
    String? cedula,
  }) async {
    final token = await getToken();
    final payload = <String, dynamic>{
      'persona': Map<String, dynamic>.from(paciente),
      'atencion': Map<String, dynamic>.from(atencion),
      'paciente_clinico': <String, dynamic>{
        'peso': paciente['peso'],
        'tipo_sangre': paciente['tipo_sangre'],
        'alergias': paciente['alergias'],
        'enfermedades_cronicas': paciente['enfermedades_cronicas'],
        'vacunas': paciente['vacunas'],
        'discapacidad': paciente['discapacidad'],
        'antecedentes_familiares': paciente['antecedentes_familiares'],
      },
      'consumos': consumos,
      if (vacunaciones != null) 'vacunaciones': vacunaciones,
    };

    if (cedula != null && cedula.isNotEmpty) {
      (payload['persona'] as Map<String, dynamic>)['cedula_identidad'] = cedula;
    }

    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/atenciones/registrar-completo'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: json.encode(payload),
          )
          .timeout(const Duration(seconds: 12));
      return json.decode(response.body);
    } catch (e) {
      if (!kIsWeb) {
        final nombre = '${paciente['nombre1'] ?? paciente['nombre'] ?? 'Paciente'} ${paciente['apellido1'] ?? paciente['apellido'] ?? ''}'.trim();
        await OfflineSyncService.enqueue(
          tipo: 'registrar_atencion',
          method: 'POST',
          endpoint: '/atenciones/registrar-completo',
          payload: payload,
          descripcion: 'Atención/Vacunación: $nombre${cedula != null && cedula.isNotEmpty ? ' ($cedula)' : ''}',
        );

        final idOp = (atencion['id_operativo'] as num?)?.toInt();
        if (idOp != null && vacunaciones != null && vacunaciones.isNotEmpty) {
          final loteIds = vacunaciones
              .map((v) => (v['id_lote_insumo'] as num?)?.toInt())
              .whereType<int>()
              .toList();
          await OfflineSyncService.descontarStockJornadaLocal(idOp, loteIds);
        }

        return {
          'success': true,
          'offline': true,
          'message': 'Sin conexión: Atención guardada localmente. Se sincronizará automáticamente al recuperar internet.',
        };
      }
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // === MÉTODOS DE SEGURIDAD / USUARIOS ===

  // Obtener lista de usuarios (Control de acceso y auditoría)
  Future<Map<String, dynamic>> getUsers() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/auth/users'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener usuarios'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Crear usuario admin/médico/etc
  Future<Map<String, dynamic>> registrarUsuario({
    required String username,
    required String email,
    required String password,
    String? role,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/register'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'username': username,
          'email': email,
          'password': password,
          if (role != null) 'role': role,
        }),
      );
      final body = json.decode(response.body);
      if (body is Map<String, dynamic>) {
        if (response.statusCode >= 400 && body['message'] == null && body['errors'] != null) {
          final errs = body['errors'] as List;
          if (errs.isNotEmpty && errs[0]['msg'] != null) {
            body['message'] = errs[0]['msg'];
          }
        }
        return body;
      }
      return {'success': false, 'message': 'Respuesta inesperada del servidor'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Actualizar usuario (incluyendo rol)
  Future<Map<String, dynamic>> updateUser({
    required int id,
    required String username,
    required String email,
    String? password,
    required String role,
  }) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/auth/users/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'username': username,
          'email': email,
          if (password != null && password.isNotEmpty) 'password': password,
          'role': role,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Eliminar usuario
  Future<Map<String, dynamic>> deleteUser(int id) async {
    final token = await getToken();
    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/auth/users/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Cerrar sesión (registra en bitácora)
  Future<Map<String, dynamic>> logout() async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/logout'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (_) {
      return {'success': false};
    }
  }

  // Habilitar / deshabilitar usuario
  Future<Map<String, dynamic>> toggleActivo(int id) async {
    final token = await getToken();
    try {
      final response = await http.patch(
        Uri.parse('$baseUrl/auth/users/$id/toggle-activo'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // === MÉTODOS DE REPORTES ===

  Future<Map<String, dynamic>> getReportesDaily({String? fecha, String? centro, String? sector}) async {
    final token = await getToken();
    try {
      final List<String> params = ['formato=json'];
      if (fecha != null && fecha.isNotEmpty) params.add('fecha=$fecha');
      if (centro != null && centro != 'Todos') params.add('centro=$centro');
      if (sector != null && sector != 'Todos') params.add('sector=$sector');
      final queryParams = '?${params.join('&')}';
      
      final response = await http.get(
        Uri.parse('$baseUrl/reportes/diario$queryParams'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener estadísticas'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> getReportStats() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/reportes/estadisticas'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener estadísticas'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // URLs de descarga de reportes Excel (incluyen token JWT para autenticación vía navegador)
  Future<String> getReporteDiarioExcelUrl({String? fecha, String? centro, String? sector}) async {
    final token = await getToken();
    final params = ['formato=excel'];
    if (fecha != null) params.add('fecha=$fecha');
    if (centro != null && centro != 'Todos') params.add('centro=$centro');
    if (sector != null && sector != 'Todos') params.add('sector=$sector');
    if (token != null && token.isNotEmpty) params.add('token=$token');
    return '$baseUrl/reportes/diario?${params.join('&')}';
  }

  Future<String> getReporteSemanalExcelUrl({required int semana, int? ano}) async {
    final token = await getToken();
    final y = ano ?? DateTime.now().year;
    final tokenParam = (token != null && token.isNotEmpty) ? '&token=$token' : '';
    return '$baseUrl/reportes/semanal?semana=$semana&ano=$y$tokenParam';
  }

  Future<String> getReporteMensualExcelUrl({required String mes, int? ano}) async {
    final token = await getToken();
    final y = ano ?? DateTime.now().year;
    final tokenParam = (token != null && token.isNotEmpty) ? '&token=$token' : '';
    return '$baseUrl/reportes/mensual?mes=$mes&ano=$y$tokenParam';
  }

  Future<String> getReporteInventarioExcelUrl() async {
    final token = await getToken();
    final tokenParam = (token != null && token.isNotEmpty) ? '?token=$token' : '';
    return '$baseUrl/reportes/inventario$tokenParam';
  }

  Future<String> getReporteDescartesExcelUrl() async {
    final token = await getToken();
    final tokenParam = (token != null && token.isNotEmpty) ? '?token=$token' : '';
    return '$baseUrl/reportes/descartes$tokenParam';
  }

  // Obtener logs de bitácora
  Future<Map<String, dynamic>> getBitacora() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/auth/bitacora'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Descartar lotes vencidos con evidencia fotográfica y acta
  Future<Map<String, dynamic>> descartarLotes({
    required List<int> ids,
    required String metodoDisposicion,
    required String fechaRetiro,
    String? justificacion,
    String? numeroActaDescarte,
    String? fotoEvidencia,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/inventario/descartar'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'ids': ids,
          'metodo_disposicion': metodoDisposicion,
          'fecha_retiro': fechaRetiro,
          if (justificacion != null) 'justificacion': justificacion,
          if (numeroActaDescarte != null) 'numero_acta_descarte': numeroActaDescarte,
          if (fotoEvidencia != null) 'foto_evidencia': fotoEvidencia,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  /// URL para descargar/visualizar la Nota de Salida en PDF para un movimiento
  Future<String> getNotaSalidaUrl(int idMovimiento) async {
    final token = await getToken();
    return '$baseUrl/inventario/movimientos/$idMovimiento/nota-salida?token=$token';
  }

  String getVerificarMovimientoUrl(int idMovimiento) {
    return '$baseUrl/inventario/movimientos/$idMovimiento/verificar';
  }

  // === MÉTODOS DE JORNADAS / OPERATIVOS DE SALUD Y CENTROS ===

  Future<Map<String, dynamic>> getOperativos({
    String? search,
    int? centroId,
    String? fechaInicio,
    String? fechaFin,
    String? estado,
    String? modalidad,
  }) async {
    final token = await getToken();
    try {
      final queryParams = <String, String>{};
      if (search != null && search.isNotEmpty) queryParams['search'] = search;
      if (centroId != null) queryParams['centro'] = centroId.toString();
      if (fechaInicio != null && fechaInicio.isNotEmpty) queryParams['fecha_inicio'] = fechaInicio;
      if (fechaFin != null && fechaFin.isNotEmpty) queryParams['fecha_fin'] = fechaFin;
      if (estado != null && estado.isNotEmpty) queryParams['estado'] = estado;
      if (modalidad != null && modalidad.isNotEmpty) queryParams['modalidad'] = modalidad;

      final uri = Uri.parse('$baseUrl/atenciones/operativos').replace(
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      final response = await http
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (!kIsWeb && decoded is Map && decoded['success'] == true) {
          await OfflineSyncService.saveCache(OfflineSyncService.cacheOperativosKey, decoded);
        }
        return decoded;
      }
      return {'success': false, 'message': 'Error al obtener jornadas/operativos'};
    } catch (e) {
      if (!kIsWeb) {
        final cached = await OfflineSyncService.readCache(OfflineSyncService.cacheOperativosKey);
        if (cached is Map<String, dynamic>) {
          return cached;
        } else if (cached is Map) {
          return Map<String, dynamic>.from(cached);
        }
      }
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }
  Future<Map<String, dynamic>> getPersonalDisponible() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/atenciones/personal-disponible'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener personal disponible'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> crearOperativo({
    int? idCentroOrganizador,
    String? nombreOperativo,
    String? nombre,
    String? modalidad,
    String? sectorComunidad,
    String? responsable,
    String? personalParticipante,
    String? tipoJornada,
    String? fechaOperativo,
    String? fechaInicio,
    String? fechaFin,
    String? lugar,
    String? descripcion,
    List<Map<String, dynamic>>? lotesBloqueados,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/atenciones/operativos'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          if (idCentroOrganizador != null) 'id_centro_organizador': idCentroOrganizador,
          'nombre_operativo': nombreOperativo ?? nombre,
          'fecha_operativo':  fechaOperativo ?? fechaInicio,
          if (fechaFin != null) 'fecha_fin': fechaFin,
          'modalidad':        modalidad ?? tipoJornada ?? 'intramural',
          if (sectorComunidad != null || lugar != null) 'sector_comunidad': sectorComunidad ?? lugar,
          if (responsable != null) 'responsable': responsable,
          if (personalParticipante != null) 'personal_participante': personalParticipante,
          'descripcion':      descripcion,
          if (lotesBloqueados != null) 'lotes_bloqueados': lotesBloqueados,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> cambiarEstadoOperativo(int id, String nuevoEstado) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/atenciones/operativos/$id/estado'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'estado': nuevoEstado,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> conciliarRetornoJornada({
    required int idOperativo,
    required List<Map<String, dynamic>> items,
    String? observacionesGenerales,
    String? metodoDisposicionDescartes,
  }) async {
    final token = await getToken();
    final payload = {
      'items': items,
      if (observacionesGenerales != null && observacionesGenerales.isNotEmpty)
        'observaciones_generales': observacionesGenerales,
      if (metodoDisposicionDescartes != null && metodoDisposicionDescartes.isNotEmpty)
        'metodo_disposicion_descartes': metodoDisposicionDescartes,
    };

    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/atenciones/operativos/$idOperativo/conciliar-retorno'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: json.encode(payload),
          )
          .timeout(const Duration(seconds: 12));
      return json.decode(response.body);
    } catch (e) {
      if (!kIsWeb) {
        await OfflineSyncService.enqueue(
          tipo: 'conciliar_jornada',
          method: 'POST',
          endpoint: '/atenciones/operativos/$idOperativo/conciliar-retorno',
          payload: payload,
          descripcion: 'Conciliación física de Jornada #$idOperativo',
        );
        return {
          'success': true,
          'offline': true,
          'data': {'acta_retorno_numero': 'PENDIENTE-SYNC'},
          'message': 'Sin conexión: Acta de recepción guardada localmente. Se sincronizará al recuperar internet.',
        };
      }
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> actualizarOperativo({
    required int id,
    String? nombreOperativo,
    String? fechaOperativo,
    String? fechaFin,
    String? descripcion,
    int? idCentroOrganizador,
  }) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/atenciones/operativos/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          if (nombreOperativo != null) 'nombre_operativo': nombreOperativo,
          if (fechaOperativo != null) 'fecha_operativo': fechaOperativo,
          if (fechaFin != null) 'fecha_fin': fechaFin,
          if (descripcion != null) 'descripcion': descripcion,
          if (idCentroOrganizador != null) 'id_centro_organizador': idCentroOrganizador,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<Map<String, dynamic>> eliminarOperativo(int id) async {
    final token = await getToken();
    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/atenciones/operativos/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  Future<String> getReporteOperativosExcelUrl({int? idOperativo, String? mes, int? ano}) async {
    final token = await getToken();
    final List<String> params = [];
    if (idOperativo != null) params.add('id_operativo=$idOperativo');
    if (mes != null && mes != 'Todos') {
      const mesesMap = {
        'ENERO': 1, 'FEBRERO': 2, 'MARZO': 3, 'ABRIL': 4,
        'MAYO': 5, 'JUNIO': 6, 'JULIO': 7, 'AGOSTO': 8,
        'SEPTIEMBRE': 9, 'OCTUBRE': 10, 'NOVIEMBRE': 11, 'DICIEMBRE': 12
      };
      if (mesesMap.containsKey(mes)) {
        params.add('mes=${mesesMap[mes]}');
      }
    }
    if (ano != null) params.add('ano=$ano');
    if (token != null && token.isNotEmpty) params.add('token=$token');
    final query = params.isNotEmpty ? '?${params.join('&')}' : '';
    return '$baseUrl/reportes/operativos$query';
  }

  Future<Map<String, dynamic>> getCentrosSalud() async {
    final token = await getToken();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/atenciones/centros'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener centros de salud'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // Actualizar datos del paciente

  Future<Map<String, dynamic>> updatePatient({
    required int id,
    required String nombre,
    String? nombre2,
    required String apellido,
    String? apellido2,
    String? cedula,
    required String fechaNacimiento,
    required String sexo,
    String? estadoCivil,
    String? ocupacion,
    String? telefono,
    String? correo,
    required String direccion,
    String? calle,
    String? numeroCasa,
    String? puntoReferencia,
    String? sector,
    // Representante
    String? nombreRepresentante,
    String? nombre2Representante,
    String? apellidoRepresentante,
    String? apellido2Representante,
    String? cedulaRepresentante,
    String? sexoRepresentante,
    String? estadoCivilRepresentante,
    String? ocupacionRepresentante,
    String? telefonoRepresentante,
    String? direccionRepresentante,
    String? parentescoRepresentante,
    // Datos clínicos
    String? tipoSangre,
    double? peso,
    String? alergias,
    String? enfermedadesCronicas,
    String? vacunas,
    String? discapacidad,
    String? antecedentesFamiliares,
    // Foráneo / Procedencia
    bool esForaneo = false,
    String? municipioProcedencia,
    String? estadoProcedencia,
    String? paisProcedencia,
  }) async {
    final token = await getToken();
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/pacientes/datos/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'nombre1': nombre,
          'nombre2': nombre2,
          'apellido1': apellido,
          'apellido2': apellido2,
          'cedula_identidad': cedula,
          'fecha_nacimiento': fechaNacimiento,
          'sexo': sexo,
          'estado_civil': estadoCivil,
          'ocupacion': ocupacion,
          'telefono': telefono,
          'correo': correo,
          'direccion': direccion,
          'calle': calle,
          'numero_casa': numeroCasa,
          'punto_referencia': puntoReferencia,
          'sector': sector,
          'nombre1_rep': nombreRepresentante,
          'nombre2_rep': nombre2Representante,
          'apellido1_rep': apellidoRepresentante,
          'apellido2_rep': apellido2Representante,
          'cedula_representante': cedulaRepresentante,
          'sexo_rep': sexoRepresentante,
          'estado_civil_rep': estadoCivilRepresentante,
          'ocupacion_rep': ocupacionRepresentante,
          'telefono_representante': telefonoRepresentante,
          'direccion_representante': direccionRepresentante,
          'parentesco_representante': parentescoRepresentante,
          'tipo_sangre': tipoSangre,
          'peso': peso,
          'alergias': alergias,
          'enfermedades_cronicas': enfermedadesCronicas,
          'vacunas': vacunas,
          'discapacidad': discapacidad,
          'antecedentes_familiares': antecedentesFamiliares,
          'es_foraneo': esForaneo,
          'municipio_procedencia': municipioProcedencia,
          'estado_procedencia': estadoProcedencia,
          'pais_procedencia': paisProcedencia,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // ─── Creación rápida de paciente al vuelo (Fase 3) ──────────────────────────
  Future<Map<String, dynamic>> crearPacienteRapido({
    required String nombre1,
    required String apellido1,
    required String sexo,
    String? nombre2,
    String? apellido2,
    String? cedulaIdentidad,
    String? fechaNacimiento,
    String? sector,
    String? parroquia,
    String? calle,
    String? numeroCasa,
    String? puntoReferencia,
    String? telefono,
    String? correo,
    // Menor dependiente
    String? cedulaRepresentante,
    String? nombreRepresentante,
    String? apellidoRepresentante,
    String? telefonoRepresentante,
    int? ordenHijo,
    bool traEsquemaPrevio = false,
    // Datos clínicos opcionales
    double? peso,
    String? tipoSangre,
    String? alergias,
    String? enfermedadesCronicas,
    String? vacunas,
    String? discapacidad,
    String? antecedentesFamiliares,
    // Foráneo / Procedencia
    bool esForaneo = false,
    String? municipioProcedencia,
    String? estadoProcedencia,
    String? paisProcedencia,
  }) async {
    final token = await getToken();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/pacientes/rapido'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'nombre1': nombre1,
          'nombre2': nombre2,
          'apellido1': apellido1,
          'apellido2': apellido2,
          'cedula_identidad': cedulaIdentidad,
          'sexo': sexo,
          'fecha_nacimiento': fechaNacimiento,
          'sector': sector,
          'parroquia': parroquia,
          'calle': calle,
          'numero_casa': numeroCasa,
          'punto_referencia': puntoReferencia,
          'telefono': telefono,
          'correo': correo,
          'es_menor': cedulaRepresentante != null && cedulaRepresentante.isNotEmpty,
          'cedula_representante': cedulaRepresentante,
          'nombre_representante': nombreRepresentante,
          'apellido_representante': apellidoRepresentante,
          'telefono_representante': telefonoRepresentante,
          'orden_hijo': ordenHijo,
          'esquema_previo_otro_centro': traEsquemaPrevio,
          if (peso != null) 'peso': peso,
          if (tipoSangre != null && tipoSangre.isNotEmpty) 'tipo_sangre': tipoSangre,
          if (alergias != null && alergias.isNotEmpty) 'alergias': alergias,
          if (enfermedadesCronicas != null && enfermedadesCronicas.isNotEmpty) 'enfermedades_cronicas': enfermedadesCronicas,
          if (vacunas != null && vacunas.isNotEmpty) 'vacunas': vacunas,
          if (discapacidad != null && discapacidad.isNotEmpty) 'discapacidad': discapacidad,
          if (antecedentesFamiliares != null && antecedentesFamiliares.isNotEmpty) 'antecedentes_familiares': antecedentesFamiliares,
          'es_foraneo': esForaneo,
          if (municipioProcedencia != null && municipioProcedencia.isNotEmpty) 'municipio_procedencia': municipioProcedencia,
          if (estadoProcedencia != null && estadoProcedencia.isNotEmpty) 'estado_procedencia': estadoProcedencia,
          if (paisProcedencia != null && paisProcedencia.isNotEmpty) 'pais_procedencia': paisProcedencia,
        }),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // ─── Actualizar datos clínicos y contacto del paciente ────────────────────────
  Future<Map<String, dynamic>> actualizarDatosClinicos({
    required int idPaciente,
    String? telefono,
    String? correo,
    String? sector,
    String? parroquia,
    String? calle,
    String? numeroCasa,
    String? puntoReferencia,
    double? peso,
    String? tipoSangre,
    String? alergias,
    String? enfermedadesCronicas,
    String? vacunas,
    String? discapacidad,
    String? antecedentesFamiliares,
    // Foráneo / Procedencia
    bool esForaneo = false,
    String? municipioProcedencia,
    String? estadoProcedencia,
    String? paisProcedencia,
  }) async {
    final token = await getToken();
    try {
      final body = <String, dynamic>{};
      if (telefono != null) body['telefono'] = telefono;
      if (correo != null) body['correo'] = correo;
      if (sector != null) body['sector'] = sector;
      if (parroquia != null) body['parroquia'] = parroquia;
      if (calle != null) body['calle'] = calle;
      if (numeroCasa != null) body['numero_casa'] = numeroCasa;
      if (puntoReferencia != null) body['punto_referencia'] = puntoReferencia;
      if (peso != null) body['peso'] = peso;
      if (tipoSangre != null) body['tipo_sangre'] = tipoSangre;
      if (alergias != null) body['alergias'] = alergias;
      if (enfermedadesCronicas != null) body['enfermedades_cronicas'] = enfermedadesCronicas;
      if (vacunas != null) body['vacunas'] = vacunas;
      if (discapacidad != null) body['discapacidad'] = discapacidad;
      if (antecedentesFamiliares != null) body['antecedentes_familiares'] = antecedentesFamiliares;
      body['es_foraneo'] = esForaneo;
      if (municipioProcedencia != null) body['municipio_procedencia'] = municipioProcedencia;
      if (estadoProcedencia != null) body['estado_procedencia'] = estadoProcedencia;
      if (paisProcedencia != null) body['pais_procedencia'] = paisProcedencia;

      final response = await http.put(
        Uri.parse('$baseUrl/pacientes/datos/$idPaciente'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );
      return json.decode(response.body);
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // ─── Obtener movimientos de inventario (Kárdex) ──────────────────────────
  Future<Map<String, dynamic>> getMovimientosInventario({
    int? idLote,
    String? tipo,
    String? desde,
    String? hasta,
  }) async {
    final token = await getToken();
    try {
      final params = <String, String>{};
      if (idLote != null) params['id_lote'] = idLote.toString();
      if (tipo != null && tipo != 'Todos') params['tipo'] = tipo;
      if (desde != null) params['desde'] = desde;
      if (hasta != null) params['hasta'] = hasta;

      final uri = Uri.parse('$baseUrl/inventario/movimientos').replace(
        queryParameters: params.isNotEmpty ? params : null,
      );
      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
      return {'success': false, 'message': 'Error al obtener movimientos de inventario'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }

  // ─── Buscar datos del representante por cédula para autocompletar ──────────
  Future<Map<String, dynamic>> buscarRepresentantePorCedula(String cedula) async {
    final token = await getToken();
    try {
      final clean = cedula.replaceAll(RegExp(r'[^0-9]'), '');
      if (clean.isEmpty) return {'success': false, 'message': 'Cédula inválida'};
      final response = await http.get(
        Uri.parse('$baseUrl/pacientes/representante/$clean'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );
      if (response.statusCode == 200) {
        final dynamic decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) {
          if (decoded['data'] is Map<String, dynamic>) {
            final inner = Map<String, dynamic>.from(decoded['data'] as Map);
            inner['success'] = decoded['success'];
            return inner;
          }
          return decoded;
        }
      }
      return {'success': false, 'message': 'No se pudo consultar el representante'};
    } catch (e) {
      return {'success': false, 'message': 'Error de conexión: $e'};
    }
  }
}

