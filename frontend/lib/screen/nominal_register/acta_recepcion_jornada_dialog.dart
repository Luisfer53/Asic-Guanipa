import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:asis_guanipa_frontend/services/api_service.dart';

class ActaRecepcionJornadaDialog extends StatefulWidget {
  final Map<String, dynamic> jornada;

  const ActaRecepcionJornadaDialog({
    super.key,
    required this.jornada,
  });

  static Future<bool?> show(
    BuildContext context, {
    required Map<String, dynamic> jornada,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ActaRecepcionJornadaDialog(jornada: jornada),
    );
  }

  @override
  State<ActaRecepcionJornadaDialog> createState() => _ActaRecepcionJornadaDialogState();
}

class _ItemRetornoRow {
  final int idOperativoStock;
  final int idLoteInsumo;
  final String nombreArticulo;
  final String tipoArticulo;
  final String numeroLote;
  final int cantidadBloqueada;
  final int cantidadUsada;
  final int cantidadRemanente;

  final TextEditingController devueltaBuenaCtrl;
  final TextEditingController descarteCtrl;
  final TextEditingController faltanteCtrl;
  final TextEditingController observacionesCtrl;
  String estadoEquipo;

  _ItemRetornoRow({
    required this.idOperativoStock,
    required this.idLoteInsumo,
    required this.nombreArticulo,
    required this.tipoArticulo,
    required this.numeroLote,
    required this.cantidadBloqueada,
    required this.cantidadUsada,
    required this.cantidadRemanente,
    required this.devueltaBuenaCtrl,
    required this.descarteCtrl,
    required this.faltanteCtrl,
    required this.observacionesCtrl,
    this.estadoEquipo = 'no_aplica',
  });
}

class _ActaRecepcionJornadaDialogState extends State<ActaRecepcionJornadaDialog> {
  final ApiService _api = ApiService();
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _observacionesGeneralesCtrl = TextEditingController();
  final TextEditingController _metodoDescarteCtrl = TextEditingController(
    text: 'Disposición en contenedor rojo de bioseguridad / Protocolo CDI Guanipa',
  );

  final List<_ItemRetornoRow> _rows = [];
  bool _enviando = false;

  static const _primary = Color(0xFF1565C0);
  static const _green = Color(0xFF2E7D32);
  static const _amber = Color(0xFFF57F17);
  static const _red = Color(0xFFC62828);

  @override
  void initState() {
    super.initState();
    _inicializarFilas();
  }

  void _inicializarFilas() {
    final List stock = widget.jornada['stockBloqueado'] ?? [];

    for (var st in stock) {
      final lote = st['lote'] ?? {};
      final art = lote['articulo'] ?? {};
      final tipo = (art['tipo'] ?? '').toString();
      final esEquipo = tipo.toLowerCase().contains('equipo');

      final bloq = (st['cantidad_bloqueada'] ?? 0) as int;
      final usada = (st['cantidad_usada'] ?? 0) as int;
      final remanente = (st['cantidad_remanente'] ?? (bloq - usada)) as int;

      final devBuena = remanente > 0 ? remanente : 0;

      final row = _ItemRetornoRow(
        idOperativoStock: st['id_operativo_stock'] ?? 0,
        idLoteInsumo: st['id_lote_insumo'] ?? 0,
        nombreArticulo: art['nombre_articulo'] ?? 'Insumo / Vacuna',
        tipoArticulo: tipo.isNotEmpty ? tipo : (esEquipo ? 'Equipo' : 'Insumo'),
        numeroLote: lote['numero_lote'] ?? 'S/L',
        cantidadBloqueada: bloq,
        cantidadUsada: usada,
        cantidadRemanente: remanente,
        devueltaBuenaCtrl: TextEditingController(text: devBuena.toString()),
        descarteCtrl: TextEditingController(text: '0'),
        faltanteCtrl: TextEditingController(text: '0'),
        observacionesCtrl: TextEditingController(),
        estadoEquipo: esEquipo ? 'operativo' : 'no_aplica',
      );

      _rows.add(row);
    }
  }

  @override
  void dispose() {
    for (var r in _rows) {
      r.devueltaBuenaCtrl.dispose();
      r.descarteCtrl.dispose();
      r.faltanteCtrl.dispose();
      r.observacionesCtrl.dispose();
    }
    _observacionesGeneralesCtrl.dispose();
    _metodoDescarteCtrl.dispose();
    super.dispose();
  }

  int get _totalDevueltoBueno => _rows.fold(0, (sum, r) => sum + (int.tryParse(r.devueltaBuenaCtrl.text) ?? 0));
  int get _totalDescartes => _rows.fold(0, (sum, r) => sum + (int.tryParse(r.descarteCtrl.text) ?? 0));
  int get _totalFaltantes => _rows.fold(0, (sum, r) => sum + (int.tryParse(r.faltanteCtrl.text) ?? 0));
  int get _equiposDefectuosos => _rows.where((r) => r.estadoEquipo == 'defectuoso').length;
  int get _equiposExtraviados => _rows.where((r) => r.estadoEquipo == 'extraviado').length;

  void _recalcularFaltante(_ItemRetornoRow row) {
    final rem = row.cantidadRemanente;
    final buena = int.tryParse(row.devueltaBuenaCtrl.text) ?? 0;
    final desc = int.tryParse(row.descarteCtrl.text) ?? 0;

    final diferencia = rem - buena - desc;
    row.faltanteCtrl.text = (diferencia > 0 ? diferencia : 0).toString();
    setState(() {});
  }

  Future<void> _confirmarYEnviar() async {
    if (_rows.isEmpty) {
      Navigator.of(context).pop(true);
      return;
    }

    // Validar si hay inconsistencias graves
    List<String> avisos = [];
    if (_totalDescartes > 0) {
      avisos.add('• $_totalDescartes unidad(es) serán registradas como Descarte Biológico con Acta Oficial.');
    }
    if (_totalFaltantes > 0) {
      avisos.add('• $_totalFaltantes unidad(es) registradas como Faltante / Merma no justificada.');
    }
    if (_equiposDefectuosos > 0) {
      avisos.add('• $_equiposDefectuosos equipo(s) médico(s) reportados en estado DEFECTUOSO.');
    }
    if (_equiposExtraviados > 0) {
      avisos.add('• $_equiposExtraviados equipo(s) médico(s) reportados como EXTRAVIADOS.');
    }

    final conf = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.assignment_turned_in_rounded, color: _primary),
            SizedBox(width: 8),
            Text('¿Finalizar Recepción Física?'),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Al confirmar el acta, los insumos y equipos en buen estado serán reincorporados al inventario disponible del CDI Guanipa.',
                style: TextStyle(fontSize: 13),
              ),
              if (avisos.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Novedades identificadas:',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.brown),
                      ),
                      const SizedBox(height: 4),
                      ...avisos.map((av) => Text(av, style: const TextStyle(fontSize: 11, color: Colors.brown))),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Text('¿Está seguro de cerrar y asentar esta recepción?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Revisar de nuevo')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirmar y Cerrar Jornada'),
          ),
        ],
      ),
    );

    if (conf != true) return;

    setState(() => _enviando = true);

    try {
      final itemsPayload = _rows.map((r) {
        return {
          'id_operativo_stock': r.idOperativoStock,
          'id_lote_insumo': r.idLoteInsumo,
          'cantidad_devuelta_buena': int.tryParse(r.devueltaBuenaCtrl.text) ?? 0,
          'cantidad_descarte': int.tryParse(r.descarteCtrl.text) ?? 0,
          'cantidad_faltante': int.tryParse(r.faltanteCtrl.text) ?? 0,
          'estado_equipo': r.estadoEquipo,
          'observaciones_retorno': r.observacionesCtrl.text.trim(),
        };
      }).toList();

      final res = await _api.conciliarRetornoJornada(
        idOperativo: widget.jornada['id_operativo'],
        items: itemsPayload,
        observacionesGenerales: _observacionesGeneralesCtrl.text.trim(),
        metodoDisposicionDescartes: _totalDescartes > 0 ? _metodoDescarteCtrl.text.trim() : null,
      );

      if (res['success'] == true) {
        if (mounted) {
          final acta = res['data']?['acta_retorno_numero'] ?? '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Recepción completada exitosamente. Acta: $acta'),
              backgroundColor: _green,
              behavior: SnackBarBehavior.floating,
            ),
          );
          Navigator.of(context).pop(true);
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(res['message'] ?? 'Error al conciliar jornada'),
              backgroundColor: _red,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error de conexión: $e'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nombreOp = widget.jornada['nombre_operativo'] ?? 'Jornada';
    final responsable = widget.jornada['responsable'] ?? 'No especificado';
    final modalidad = widget.jornada['modalidad'] ?? 'intramural';
    final sector = widget.jornada['sector_comunidad'] ?? widget.jornada['lugar'] ?? 'CDI Pedro Urbina';

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1050, maxHeight: 780),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.fact_check_rounded, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mesa de Recepción y Conciliación Física de Jornada',
                          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Verificación de insumos, biológicos y equipos retornados del campo • CDI Guanipa',
                          style: TextStyle(color: Colors.grey.shade400, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
            ),

            // Banner informativo del operativo
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              color: const Color(0xFFF1F5F9),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(Icons.campaign_rounded, size: 16, color: _primary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            nombreOp,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Row(
                    children: [
                      const Icon(Icons.person_pin_circle_rounded, size: 16, color: Color(0xFF0D9488)),
                      const SizedBox(width: 4),
                      Text('Responsable: $responsable', style: const TextStyle(fontSize: 12, color: Color(0xFF334155))),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Row(
                    children: [
                      const Icon(Icons.place_rounded, size: 16, color: Color(0xFF7C3AED)),
                      const SizedBox(width: 4),
                      Text('Ubicación: $sector ($modalidad)', style: const TextStyle(fontSize: 12, color: Color(0xFF334155))),
                    ],
                  ),
                ],
              ),
            ),

            // Contenido scrollable
            Expanded(
              child: _rows.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          const Text(
                            'Esta jornada no tiene insumos o equipos registrados en su stock.',
                            style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    )
                  : Form(
                      key: _formKey,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Resumen de Novedades / Totales en vivo
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.02),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceAround,
                                children: [
                                  _buildCounterCard(
                                    'Retorno Óptimo',
                                    '$_totalDevueltoBueno unids.',
                                    Icons.check_circle_outline_rounded,
                                    _green,
                                    'Vuelven al stock disponible',
                                  ),
                                  _buildCounterCard(
                                    'Descartes Biológicos',
                                    '$_totalDescartes unids.',
                                    Icons.delete_sweep_rounded,
                                    _red,
                                    'Genera acta de descarte',
                                  ),
                                  _buildCounterCard(
                                    'Faltantes / Pérdida',
                                    '$_totalFaltantes unids.',
                                    Icons.warning_amber_rounded,
                                    _amber,
                                    'Mermas sin retornar',
                                  ),
                                  _buildCounterCard(
                                    'Equipos Defectuosos',
                                    '$_equiposDefectuosos equipo(s)',
                                    Icons.build_circle_outlined,
                                    Colors.purple,
                                    'Reporte a mantenimiento',
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Tabla de verificación física
                            const Text(
                              'Detalle de Ítems e Insumos a Conciliar:',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
                            ),
                            const SizedBox(height: 8),

                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(minWidth: 980),
                                    child: DataTable(
                                      headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                                      columnSpacing: 16,
                                      horizontalMargin: 16,
                                      headingTextStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF334155)),
                                      dataTextStyle: const TextStyle(fontSize: 12, color: Color(0xFF1E293B)),
                                      columns: const [
                                        DataColumn(label: Text('Artículo / Lote')),
                                        DataColumn(label: Text('Salida')),
                                        DataColumn(label: Text('Aplicadas')),
                                        DataColumn(label: Text('Remanente')),
                                        DataColumn(label: Text('Físico Bueno')),
                                        DataColumn(label: Text('Descarte')),
                                        DataColumn(label: Text('Faltante')),
                                        DataColumn(label: Text('Estado Equipo')),
                                        DataColumn(label: Text('Observación')),
                                      ],
                                      rows: _rows.map((row) {
                                        final esEquipo = row.tipoArticulo.toLowerCase().contains('equipo');

                                        return DataRow(
                                          cells: [
                                            // Artículo / Lote
                                            DataCell(
                                              SizedBox(
                                                width: 170,
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                    Text(
                                                      row.nombreArticulo,
                                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                    Text(
                                                      'Lote: ${row.numeroLote} • ${row.tipoArticulo}',
                                                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 10),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            // Salida (Bloqueada)
                                            DataCell(
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.blue.shade50,
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '${row.cantidadBloqueada}',
                                                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue.shade900),
                                                ),
                                              ),
                                            ),
                                            // Aplicadas / Usadas
                                            DataCell(
                                              Text(
                                                '${row.cantidadUsada}',
                                                style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                                              ),
                                            ),
                                            // Remanente teórico
                                            DataCell(
                                              Text(
                                                '${row.cantidadRemanente}',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: row.cantidadRemanente > 0 ? _green : Colors.grey,
                                                ),
                                              ),
                                            ),
                                            // Físico Bueno (Editable)
                                            DataCell(
                                              SizedBox(
                                                width: 65,
                                                child: TextFormField(
                                                  controller: row.devueltaBuenaCtrl,
                                                  keyboardType: TextInputType.number,
                                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                                  decoration: InputDecoration(
                                                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                                    focusedBorder: OutlineInputBorder(
                                                      borderRadius: BorderRadius.circular(6),
                                                      borderSide: const BorderSide(color: _green, width: 2),
                                                    ),
                                                  ),
                                                  onChanged: (_) => _recalcularFaltante(row),
                                                ),
                                              ),
                                            ),
                                            // Descarte (Editable)
                                            DataCell(
                                              SizedBox(
                                                width: 65,
                                                child: TextFormField(
                                                  controller: row.descarteCtrl,
                                                  keyboardType: TextInputType.number,
                                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: (int.tryParse(row.descarteCtrl.text) ?? 0) > 0 ? _red : Colors.black,
                                                  ),
                                                  decoration: InputDecoration(
                                                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                                    focusedBorder: OutlineInputBorder(
                                                      borderRadius: BorderRadius.circular(6),
                                                      borderSide: const BorderSide(color: _red, width: 2),
                                                    ),
                                                  ),
                                                  onChanged: (_) => _recalcularFaltante(row),
                                                ),
                                              ),
                                            ),
                                            // Faltante (Editable / Recalculado)
                                            DataCell(
                                              SizedBox(
                                                width: 65,
                                                child: TextFormField(
                                                  controller: row.faltanteCtrl,
                                                  keyboardType: TextInputType.number,
                                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: (int.tryParse(row.faltanteCtrl.text) ?? 0) > 0 ? _amber : Colors.black,
                                                  ),
                                                  decoration: InputDecoration(
                                                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                                  ),
                                                  onChanged: (_) => setState(() {}),
                                                ),
                                              ),
                                            ),
                                            // Estado de Equipo (Selector)
                                            DataCell(
                                              esEquipo
                                                  ? SizedBox(
                                                      width: 125,
                                                      child: DropdownButtonFormField<String>(
                                                        value: row.estadoEquipo,
                                                        isDense: true,
                                                        style: const TextStyle(fontSize: 11, color: Colors.black),
                                                        decoration: const InputDecoration(
                                                          contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                                                          border: OutlineInputBorder(),
                                                        ),
                                                        items: const [
                                                          DropdownMenuItem(value: 'operativo', child: Text('Operativo')),
                                                          DropdownMenuItem(value: 'defectuoso', child: Text('Defectuoso')),
                                                          DropdownMenuItem(value: 'extraviado', child: Text('Extraviado')),
                                                        ],
                                                        onChanged: (val) {
                                                          if (val != null) {
                                                            setState(() => row.estadoEquipo = val);
                                                          }
                                                        },
                                                      ),
                                                    )
                                                  : const Text('No aplica', style: TextStyle(color: Colors.grey, fontSize: 11)),
                                            ),
                                            // Observación por ítem
                                            DataCell(
                                              SizedBox(
                                                width: 130,
                                                child: TextFormField(
                                                  controller: row.observacionesCtrl,
                                                  style: const TextStyle(fontSize: 11),
                                                  decoration: const InputDecoration(
                                                    hintText: 'Ej. Cadena rota',
                                                    hintStyle: TextStyle(fontSize: 10),
                                                    contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                                                    border: OutlineInputBorder(),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),

                            // Sección adicional si hay descartes biológicos
                            if (_totalDescartes > 0) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.red.shade200),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.warning_amber_rounded, color: _red, size: 20),
                                        const SizedBox(width: 8),
                                        const Text(
                                          'Protocolo Obligatorio de Descarte Biológico:',
                                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _red),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'Se generará automáticamente un movimiento oficial de Descarte en el libro de inventario por ruptura de cadena de frío o daño en campo.',
                                      style: TextStyle(fontSize: 11, color: Color(0xFF7F1D1D)),
                                    ),
                                    const SizedBox(height: 10),
                                    TextFormField(
                                      controller: _metodoDescarteCtrl,
                                      style: const TextStyle(fontSize: 12),
                                      decoration: InputDecoration(
                                        labelText: 'Método / Procedimiento de Disposición Final',
                                        labelStyle: const TextStyle(fontSize: 12),
                                        filled: true,
                                        fillColor: Colors.white,
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],

                            // Observaciones generales del acta
                            TextFormField(
                              controller: _observacionesGeneralesCtrl,
                              maxLines: 2,
                              style: const TextStyle(fontSize: 12),
                              decoration: InputDecoration(
                                labelText: 'Observaciones Generales de la Recepción (Opcional)',
                                hintText: 'Detallar cualquier incidente durante el traslado o recepción en el CDI...',
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),

            // Footer con botones de acción
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  Text(
                    '${_rows.length} ítem(s) en verificación',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Cancelar', style: TextStyle(color: Color(0xFF64748B))),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: _enviando
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(
                      _enviando ? 'Procesando Retorno...' : 'Confirmar Recepción y Cerrar Jornada',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    onPressed: _enviando ? null : _confirmarYEnviar,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCounterCard(String title, String count, IconData icon, Color color, String subtitle) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
              Text(count, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
              Text(subtitle, style: const TextStyle(fontSize: 9, color: Color(0xFF64748B))),
            ],
          ),
        ],
      ),
    );
  }
}
