import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:asis_guanipa_frontend/services/api_service.dart';
import 'package:asis_guanipa_frontend/models/paciente.dart';
import 'package:asis_guanipa_frontend/utils/upper_case_text_formatter.dart';
import 'package:asis_guanipa_frontend/utils/date_text_formatter.dart';

class CreatePatientDialog extends StatefulWidget {
  final Function([String? searchKey]) onPatientCreated;
  final Paciente? paciente;

  const CreatePatientDialog({
    super.key,
    required this.onPatientCreated,
    this.paciente,
  });

  @override
  State<CreatePatientDialog> createState() => _CreatePatientDialogState();
}

class _CreatePatientDialogState extends State<CreatePatientDialog> {
  final _formKey = GlobalKey<FormState>();
  final _apiService = ApiService();

  List<String> _sectores = [
    'El Carmen I',
    'El Carmen II',
    'Monte Verde',
    'Rómulo Gallegos',
    'Valmore Rodríguez',
    'San José de Guanipa Centro',
    'San José I',
    'San José II',
    'Vista al Sol',
    'La Espinal I',
    'La Espinal II',
    'Cantaura',
    'Central',
    'Barrio Blanco',
    'Inam',
    'Bicentenario I',
    'Bicentenario II',
    'Bicentenario III',
    'Nueve de Diciembre',
    'Las Malvinas',
    'La Floresta',
    'Simón Bolívar I',
    'Simón Bolívar II',
    'Andrés Bello',
    '19 de Marzo',
    'José Antonio Anzoátegui',
    'Sabana de Guanipa',
    'Cristóbal Colón',
    'Girardot',
    'Los Claveles',
    'Las Torres',
    'Ezequiel Zamora',
    'El Basquero I',
    'El Basquero II',
    'Los Olivos',
    'Umberto Sivanovi',
    'Alberto Ravell',
    'California',
    'Sucre',
    'Francisco de Miranda',
    'La Victoria',
    'Sector Sur',
    'Sector Norte',
    'Sector Este',
    'Sector Oeste',
    'Zona Industrial I',
    'Zona Industrial II',
    'La Ceiba',
    'El Mirador',
    'San José Obrero',
    'Los Rosales',
    'Santa Elena',
    '12 de Octubre',
    'Colinas de Guanipa',
    'Campo Oficina',
    'La Perla',
    'La Charneca',
    'San Francisco',
    'Guayabal',
    'Los Pinos',
    'El Palmar',
    'Bella Vista',
    'Santa Rosa',
    'San Rafael',
    'Los Laureles',
    'Las Mercedes',
    '23 de Enero',
    'San Martín',
  ];

  // ── Datos personales del paciente ──
  final _nombre1Ctrl = TextEditingController();
  final _nombre2Ctrl = TextEditingController();
  final _apellido1Ctrl = TextEditingController();
  final _apellido2Ctrl = TextEditingController();
  final _cedulaCtrl = TextEditingController();
  final _telefonoCtrl = TextEditingController();
  final _correoCtrl = TextEditingController();
  final _ocupacionCtrl = TextEditingController();
  String? _sexo;
  String? _estadoCivil;
  DateTime? _fechaNacimiento;
  final _fechaNacCtrl = TextEditingController();

  // ── Dirección de habitación del paciente ──
  bool _esForaneo = false;
  final _estadoProcCtrl = TextEditingController();
  final _municipioProcCtrl = TextEditingController();
  String? _selectedSector;
  final _calleCtrl = TextEditingController();
  final _numeroCasaCtrl = TextEditingController();
  final _puntoRefCtrl = TextEditingController();

  // ── Representante (solo para menores) ──
  final _nom1RepCtrl = TextEditingController();
  final _nom2RepCtrl = TextEditingController();
  final _ape1RepCtrl = TextEditingController();
  final _ape2RepCtrl = TextEditingController();
  final _cedRepCtrl = TextEditingController();
  final _telRepCtrl = TextEditingController();
  final _ocupRepCtrl = TextEditingController();
  final _parentescoCtrl = TextEditingController();
  String? _sexoRep;
  String? _estadoCivilRep;
  Timer? _repSearchDebounce;
  bool _buscandoRepresentante = false;
  String? _infoRepresentanteEncontrado;

  // ── Datos clínicos ──
  final _pesoCtrl = TextEditingController();
  final _alergiasCtrl = TextEditingController();
  final _enfermedadesCtrl = TextEditingController();
  final _vacunasCtrl = TextEditingController();
  final _discapacidadCtrl = TextEditingController();
  final _antecedentesFamCtrl = TextEditingController();
  String? _tipoSangre;

  static const List<String> _tiposSangre = [
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
  ];
  static const List<String> _estadosCiviles = [
    'Soltero(a)',
    'Casado(a)',
    'Divorciado(a)',
    'Viudo(a)',
    'Concubinato',
  ];

  bool _isLoading = false;
  bool _sinCedula = false;

  bool get _isMinor {
    if (_sinCedula) return true;
    if (_fechaNacimiento == null) return false;
    final today = DateTime.now();
    int age = today.year - _fechaNacimiento!.year;
    if (today.month < _fechaNacimiento!.month ||
        (today.month == _fechaNacimiento!.month &&
            today.day < _fechaNacimiento!.day)) {
      age--;
    }
    return age < 18;
  }

  @override
  void initState() {
    super.initState();
    _fetchSectores();
    if (widget.paciente != null) {
      final p = widget.paciente!;
      _nombre1Ctrl.text = p.persona?.nombre1 ?? p.nombre;
      _nombre2Ctrl.text = p.persona?.nombre2 ?? '';
      _apellido1Ctrl.text = p.persona?.apellido1 ?? p.apellido;
      _apellido2Ctrl.text = p.persona?.apellido2 ?? '';
      _cedulaCtrl.text = p.persona?.cedulaIdentidad ?? '';
      _telefonoCtrl.text = p.telefono ?? '';
      _correoCtrl.text = p.persona?.correo ?? '';
      _ocupacionCtrl.text = p.persona?.ocupacion ?? '';
      _sexo = p.sexo.isNotEmpty ? p.sexo : 'M';
      if (p.persona?.estadoCivil != null)
        _estadoCivil = p.persona!.estadoCivil!;

      // Dirección
      if (p.esForaneo) {
        _esForaneo = true;
        _estadoProcCtrl.text = p.estadoProcedencia ?? '';
        _municipioProcCtrl.text = p.municipioProcedencia ?? '';
      }
      final dir = p.direccion ?? '';
      if (dir.contains(' - Sector: ')) {
        final parts = dir.split(' - Sector: ');
        _calleCtrl.text = parts[0];
        if (_sectores.contains(parts[1])) _selectedSector = parts[1];
      } else {
        _calleCtrl.text = dir;
      }

      if (p.fechaNacimiento.isNotEmpty) {
        _fechaNacimiento = DateTime.tryParse(p.fechaNacimiento);
        if (_fechaNacimiento != null) {
          _fechaNacCtrl.text =
              '${_fechaNacimiento!.day.toString().padLeft(2, '0')}/${_fechaNacimiento!.month.toString().padLeft(2, '0')}/${_fechaNacimiento!.year}';
        }
      }

      // Representante
      _nom1RepCtrl.text = p.representante?.nombre1 ?? '';
      _nom2RepCtrl.text = p.representante?.nombre2 ?? '';
      _ape1RepCtrl.text = p.representante?.apellido1 ?? '';
      _ape2RepCtrl.text = p.representante?.apellido2 ?? '';
      _cedRepCtrl.text = p.cedulaRepresentante ?? '';
      _telRepCtrl.text = p.telefonoRepresentante ?? '';
      _parentescoCtrl.text = p.parentescoRepresentante ?? '';

      // Clínicos
      _pesoCtrl.text = p.peso != null ? p.peso.toString() : '';
      _tipoSangre = p.tipoSangre;
      _alergiasCtrl.text = p.alergias ?? '';
      _enfermedadesCtrl.text = p.enfermedadesCronicas ?? '';
      _vacunasCtrl.text = p.vacunas ?? '';
      _discapacidadCtrl.text = p.discapacidad ?? '';
      _antecedentesFamCtrl.text = p.antecedentesFamiliares ?? '';
    }
  }

  Future<void> _fetchSectores() async {
    try {
      final res = await _apiService.getSectores();
      if (res['success'] == true && res['data'] != null) {
        final List data = res['data'];
        final fetchedNames = data
            .map<String>((s) => s['nombre_sector'].toString())
            .toList();
        if (fetchedNames.isNotEmpty && mounted) {
          setState(() {
            _sectores = fetchedNames;
          });
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _repSearchDebounce?.cancel();
    _nombre1Ctrl.dispose();
    _nombre2Ctrl.dispose();
    _apellido1Ctrl.dispose();
    _apellido2Ctrl.dispose();
    _cedulaCtrl.dispose();
    _telefonoCtrl.dispose();
    _correoCtrl.dispose();
    _ocupacionCtrl.dispose();
    _calleCtrl.dispose();
    _numeroCasaCtrl.dispose();
    _puntoRefCtrl.dispose();
    _estadoProcCtrl.dispose();
    _municipioProcCtrl.dispose();
    _nom1RepCtrl.dispose();
    _nom2RepCtrl.dispose();
    _ape1RepCtrl.dispose();
    _ape2RepCtrl.dispose();
    _cedRepCtrl.dispose();
    _telRepCtrl.dispose();
    _ocupRepCtrl.dispose();
    _parentescoCtrl.dispose();
    _pesoCtrl.dispose();
    _alergiasCtrl.dispose();
    _enfermedadesCtrl.dispose();
    _vacunasCtrl.dispose();
    _discapacidadCtrl.dispose();
    _antecedentesFamCtrl.dispose();
    _fechaNacCtrl.dispose();
    super.dispose();
  }

  void _onCedulaRepChanged(String val) {
    _repSearchDebounce?.cancel();
    final digits = val.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 5) {
      if (_infoRepresentanteEncontrado != null) {
        setState(() => _infoRepresentanteEncontrado = null);
      }
      return;
    }

    _repSearchDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      setState(() => _buscandoRepresentante = true);
      try {
        final res = await _apiService.buscarRepresentantePorCedula(digits);
        if (!mounted) return;
        final data = (res.containsKey('data') && res['data'] is Map<String, dynamic>)
            ? res['data'] as Map<String, dynamic>
            : res;

        if (data['encontrado'] == true || res['encontrado'] == true) {
          final targetData = (data['encontrado'] == true) ? data : res;
          final nom1 = (targetData['nombre1'] as String? ?? '').trim();
          final nom2 = (targetData['nombre2'] as String? ?? '').trim();
          final ape1 = (targetData['apellido1'] as String? ?? '').trim();
          final ape2 = (targetData['apellido2'] as String? ?? '').trim();
          final tel = (targetData['telefono'] as String? ?? '').trim();
          final ocup = (targetData['ocupacion'] as String? ?? '').trim();
          final dir = targetData['direccion'] as Map<String, dynamic>?;
          final int totalHijos = (targetData['hijos_registrados'] as num?)?.toInt() ?? 0;
          final nomCompleto = (targetData['nombre_completo'] as String? ?? '').trim();

          setState(() {
            if (nom1.isNotEmpty) _nom1RepCtrl.text = nom1;
            if (nom2.isNotEmpty) _nom2RepCtrl.text = nom2;
            if (ape1.isNotEmpty) _ape1RepCtrl.text = ape1;
            if (ape2.isNotEmpty) _ape2RepCtrl.text = ape2;
            if (tel.isNotEmpty) _telRepCtrl.text = tel;
            if (ocup.isNotEmpty && _ocupRepCtrl.text.isEmpty) _ocupRepCtrl.text = ocup;

            if (dir != null) {
              final sec = dir['sector'] as String?;
              final cal = dir['calle'] as String?;
              final cas = dir['numero_casa'] as String?;
              final ref = dir['punto_referencia'] as String?;

              if (sec != null && sec.isNotEmpty && (_selectedSector == null || _selectedSector!.isEmpty)) {
                if (!_sectores.contains(sec)) {
                  _sectores.add(sec);
                }
                _selectedSector = sec;
              }
              if (cal != null && cal.isNotEmpty && _calleCtrl.text.isEmpty) _calleCtrl.text = cal;
              if (cas != null && cas.isNotEmpty && _numeroCasaCtrl.text.isEmpty) _numeroCasaCtrl.text = cas;
              if (ref != null && ref.isNotEmpty && _puntoRefCtrl.text.isEmpty) _puntoRefCtrl.text = ref;
            }

            _infoRepresentanteEncontrado = '$nomCompleto ($totalHijos dependiente${totalHijos == 1 ? "" : "s"} registrado${totalHijos == 1 ? "" : "s"})';
          });
        } else {
          setState(() {
            _infoRepresentanteEncontrado = null;
          });
        }
      } catch (_) {
      } finally {
        if (mounted) setState(() => _buscandoRepresentante = false);
      }
    });
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _fechaNacimiento ?? DateTime.now().subtract(const Duration(days: 365 * 18)),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _fechaNacimiento = picked;
        _fechaNacCtrl.text =
            '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
      });
    }
  }

  Future<void> _crearPaciente() async {
    if (!_formKey.currentState!.validate()) return;
    if (_sexo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor seleccione el sexo del paciente')),
      );
      return;
    }
    final parsedFecha = DateTextFormatter.parse(_fechaNacCtrl.text);
    if (parsedFecha == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Por favor ingrese una fecha de nacimiento válida (DD/MM/AAAA)'),
        ),
      );
      return;
    }
    _fechaNacimiento = parsedFecha;
    if (!_esForaneo && _selectedSector == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor seleccione el sector / comunidad')),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final isEditMode = widget.paciente != null;
    final Map<String, dynamic> response;

    // Construir dirección como string para compatibilidad con el parser del backend
    final String calleVal = _calleCtrl.text.trim();
    final String casaVal = _numeroCasaCtrl.text.trim();
    final String refVal = _puntoRefCtrl.text.trim();
    final String dirFinal = [
      if (calleVal.isNotEmpty) calleVal,
      if (casaVal.isNotEmpty) 'Casa $casaVal',
      if (refVal.isNotEmpty) refVal,
      if (_selectedSector != null) '- Sector: $_selectedSector',
    ].join(' ');

    if (isEditMode) {
      response = await _apiService.updatePatient(
        id: widget.paciente!.id,
        nombre: _nombre1Ctrl.text.trim(),
        apellido: _apellido1Ctrl.text.trim(),
        cedula: _cedulaCtrl.text.trim().isNotEmpty ? _cedulaCtrl.text.trim() : null,
        fechaNacimiento: _fechaNacimiento!.toIso8601String().split('T')[0],
        sexo: _sexo ?? 'M',
        telefono: _telefonoCtrl.text.trim().isNotEmpty
            ? _telefonoCtrl.text.trim()
            : null,
        direccion: dirFinal,
        nombreRepresentante: _isMinor ? _nom1RepCtrl.text.trim() : null,
        apellidoRepresentante: _isMinor ? _ape1RepCtrl.text.trim() : null,
        cedulaRepresentante: _isMinor ? _cedRepCtrl.text.trim() : null,
        telefonoRepresentante: _isMinor ? _telRepCtrl.text.trim() : null,
        direccionRepresentante: null,
        tipoSangre: _tipoSangre,
        peso: _pesoCtrl.text.trim().isNotEmpty
            ? double.tryParse(_pesoCtrl.text.trim())
            : null,
        alergias: _alergiasCtrl.text.trim().isNotEmpty
            ? _alergiasCtrl.text.trim()
            : null,
        enfermedadesCronicas: _enfermedadesCtrl.text.trim().isNotEmpty
            ? _enfermedadesCtrl.text.trim()
            : null,
        discapacidad: _discapacidadCtrl.text.trim().isNotEmpty
            ? _discapacidadCtrl.text.trim()
            : null,
        antecedentesFamiliares: _antecedentesFamCtrl.text.trim().isNotEmpty
            ? _antecedentesFamCtrl.text.trim()
            : null,
        esForaneo: _esForaneo,
        municipioProcedencia: _esForaneo && _municipioProcCtrl.text.trim().isNotEmpty ? _municipioProcCtrl.text.trim() : null,
        estadoProcedencia: _esForaneo && _estadoProcCtrl.text.trim().isNotEmpty ? _estadoProcCtrl.text.trim() : null,
      );
    } else {
      response = await _apiService.crearPaciente(
        nombre: _nombre1Ctrl.text.trim(),
        nombre2: _nombre2Ctrl.text.trim().isNotEmpty
            ? _nombre2Ctrl.text.trim()
            : null,
        apellido: _apellido1Ctrl.text.trim(),
        apellido2: _apellido2Ctrl.text.trim().isNotEmpty
            ? _apellido2Ctrl.text.trim()
            : null,
        cedula: _cedulaCtrl.text.trim(),
        fechaNacimiento: _fechaNacimiento!.toIso8601String().split('T')[0],
        sexo: _sexo!,
        estadoCivil: _estadoCivil,
        ocupacion: _ocupacionCtrl.text.trim().isNotEmpty
            ? _ocupacionCtrl.text.trim()
            : null,
        telefono: _telefonoCtrl.text.trim().isNotEmpty
            ? _telefonoCtrl.text.trim()
            : null,
        correo: _correoCtrl.text.trim().isNotEmpty
            ? _correoCtrl.text.trim()
            : null,
        calle: calleVal.isNotEmpty ? calleVal : null,
        numeroCasa: casaVal.isNotEmpty ? casaVal : null,
        puntoReferencia: refVal.isNotEmpty ? refVal : null,
        sector: _selectedSector ?? '',
        // Representante
        nombreRepresentante: _isMinor ? _nom1RepCtrl.text.trim() : null,
        nombre2Representante: _isMinor && _nom2RepCtrl.text.trim().isNotEmpty
            ? _nom2RepCtrl.text.trim()
            : null,
        apellidoRepresentante: _isMinor ? _ape1RepCtrl.text.trim() : null,
        apellido2Representante: _isMinor && _ape2RepCtrl.text.trim().isNotEmpty
            ? _ape2RepCtrl.text.trim()
            : null,
        cedulaRepresentante: _isMinor ? _cedRepCtrl.text.trim() : null,
        sexoRepresentante: _isMinor ? _sexoRep : null,
        estadoCivilRepresentante: _isMinor ? _estadoCivilRep : null,
        ocupacionRepresentante: _isMinor && _ocupRepCtrl.text.trim().isNotEmpty
            ? _ocupRepCtrl.text.trim()
            : null,
        telefonoRepresentante: _isMinor ? _telRepCtrl.text.trim() : null,
        parentescoRepresentante: _isMinor ? _parentescoCtrl.text.trim() : null,
        // Clínicos
        tipoSangre: _tipoSangre,
        peso: _pesoCtrl.text.trim().isNotEmpty
            ? double.tryParse(_pesoCtrl.text.trim())
            : null,
        alergias: _alergiasCtrl.text.trim().isNotEmpty
            ? _alergiasCtrl.text.trim()
            : null,
        enfermedadesCronicas: _enfermedadesCtrl.text.trim().isNotEmpty
            ? _enfermedadesCtrl.text.trim()
            : null,
        vacunas: _vacunasCtrl.text.trim().isNotEmpty
            ? _vacunasCtrl.text.trim()
            : null,
        discapacidad: _discapacidadCtrl.text.trim().isNotEmpty
            ? _discapacidadCtrl.text.trim()
            : null,
        antecedentesFamiliares: _antecedentesFamCtrl.text.trim().isNotEmpty
            ? _antecedentesFamCtrl.text.trim()
            : null,
        esForaneo: _esForaneo,
        municipioProcedencia: _esForaneo && _municipioProcCtrl.text.trim().isNotEmpty ? _municipioProcCtrl.text.trim() : null,
        estadoProcedencia: _esForaneo && _estadoProcCtrl.text.trim().isNotEmpty ? _estadoProcCtrl.text.trim() : null,
      );
    }

    setState(() {
      _isLoading = false;
    });

    if (mounted) {
      if (response['success'] == true) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              response['message'] ??
                  (isEditMode
                      ? 'Paciente actualizado'
                      : 'Paciente registrado exitosamente'),
            ),
            backgroundColor: Colors.green,
          ),
        );
        final String searchKey = _cedulaCtrl.text.trim().isNotEmpty
            ? _cedulaCtrl.text.trim()
            : (_nombre1Ctrl.text.trim().isNotEmpty
                  ? _nombre1Ctrl.text.trim()
                  : '');
        widget.onPatientCreated(searchKey);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              response['message'] ??
                  (isEditMode
                      ? 'Error al actualizar'
                      : 'Error al registrar paciente'),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 650;
    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 24, vertical: isMobile ? 12 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(isMobile ? 16 : 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Header ──
                Row(
                  children: [
                    Icon(
                      widget.paciente != null
                          ? Icons.edit_outlined
                          : Icons.person_add_outlined,
                      color: const Color(0xFF0D47A1),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      widget.paciente != null
                          ? 'Editar Paciente'
                          : 'Registrar Paciente',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0D47A1),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ─────────────────────────────────────────────
                // SECCIÓN 1: DATOS PERSONALES
                // ─────────────────────────────────────────────
                _sectionHeader(Icons.person, 'Datos Personales'),
                const SizedBox(height: 12),

                // Nombres
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _nombre1Ctrl,
                        'Primer Nombre *',
                        required: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _field(_nombre2Ctrl, 'Segundo Nombre')),
                  ],
                ),
                const SizedBox(height: 12),
                // Apellidos
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _apellido1Ctrl,
                        'Primer Apellido *',
                        required: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _field(_apellido2Ctrl, 'Segundo Apellido')),
                  ],
                ),
                const SizedBox(height: 12),

                // Fecha nacimiento con teclado directo y botón opcional de calendario
                TextFormField(
                  controller: _fechaNacCtrl,
                  keyboardType: TextInputType.datetime,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d/]')),
                    DateTextFormatter(),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Fecha de Nacimiento (DD/MM/AAAA) *',
                    hintText: 'DD/MM/AAAA',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.cake_outlined),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.calendar_today_outlined),
                      tooltip: 'Abrir calendario',
                      onPressed: () => _selectDate(context),
                    ),
                  ),
                  onChanged: (val) {
                    final dt = DateTextFormatter.parse(val);
                    if (dt != null) {
                      setState(() {
                        _fechaNacimiento = dt;
                      });
                    }
                  },
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Ingrese la fecha de nacimiento';
                    }
                    if (DateTextFormatter.parse(val) == null) {
                      return 'Fecha inválida (use formato DD/MM/AAAA)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Opción rápida: Paciente sin cédula / Recién Nacido
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _sinCedula ? Colors.blue.shade50 : Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _sinCedula ? Colors.blue.shade300 : Colors.grey.shade300),
                  ),
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Paciente sin cédula / Recién Nacido (Dependiente)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Se registrará bajo la tutela del representante legal',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: _sinCedula,
                    activeColor: const Color(0xFF1565C0),
                    onChanged: (val) {
                      setState(() {
                        _sinCedula = val ?? false;
                        if (_sinCedula) {
                          _cedulaCtrl.clear();
                          _fechaNacimiento ??= DateTime.now();
                          if (_fechaNacCtrl.text.isEmpty) {
                            final now = DateTime.now();
                            _fechaNacCtrl.text =
                                '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
                          }
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(height: 12),

                // Cédula del paciente (siempre visible; opcional para menores o recién nacidos)
                _field(
                  _cedulaCtrl,
                  _isMinor
                      ? 'Cédula de Identidad del Menor (Opcional)'
                      : (_sinCedula ? 'Cédula de Identidad (Opcional)' : 'Cédula de Identidad *'),
                  icon: Icons.badge_outlined,
                  keyboardType: TextInputType.number,
                  required: !_isMinor && !_sinCedula,
                  requiredMsg: 'La cédula es requerida para mayores de edad',
                  helperText: _isMinor
                      ? 'Opcional si el menor aún no posee cédula propia'
                      : (_sinCedula ? 'Opcional para pacientes dependientes' : null),
                ),
                const SizedBox(height: 12),
                const SizedBox(height: 12),

                // Sexo y Estado Civil
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _sexo,
                        hint: const Text('Seleccionar Sexo...'),
                        decoration: const InputDecoration(
                          labelText: 'Sexo *',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.wc_outlined),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'M',
                            child: Text('Masculino'),
                          ),
                          DropdownMenuItem(value: 'F', child: Text('Femenino')),
                        ],
                        onChanged: (v) => setState(() => _sexo = v),
                        validator: (v) => v == null ? 'Seleccione sexo' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _estadoCivil,
                        hint: const Text('Seleccionar Estado Civil...'),
                        decoration: const InputDecoration(
                          labelText: 'Estado Civil',
                          border: OutlineInputBorder(),
                        ),
                        items: _estadosCiviles
                            .map(
                              (e) => DropdownMenuItem(value: e, child: Text(e)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _estadoCivil = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Ocupación
                _field(_ocupacionCtrl, 'Ocupación', icon: Icons.work_outline),
                const SizedBox(height: 12),

                // Teléfono y Correo
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _telefonoCtrl,
                        'Teléfono',
                        icon: Icons.phone_outlined,
                        keyboardType: TextInputType.phone,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _field(
                        _correoCtrl,
                        'Correo Electrónico',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ─────────────────────────────────────────────
                // SECCIÓN 2: DIRECCIÓN DE HABITACIÓN
                // ─────────────────────────────────────────────
                _sectionHeader(Icons.home, 'Dirección de Habitación'),
                const SizedBox(height: 12),

                // Toggle Paciente Foráneo
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _esForaneo ? Colors.deepPurple.shade50 : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _esForaneo ? Colors.deepPurple.shade300 : Colors.grey.shade300,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _esForaneo ? Icons.flight_takeoff : Icons.home_outlined,
                        size: 20,
                        color: _esForaneo ? Colors.deepPurple : Colors.grey.shade600,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '¿Paciente Foráneo? (De otro municipio, estado o país)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _esForaneo ? FontWeight.bold : FontWeight.w500,
                            color: _esForaneo ? Colors.deepPurple.shade900 : const Color(0xFF334155),
                          ),
                        ),
                      ),
                      Switch(
                        value: _esForaneo,
                        activeColor: Colors.deepPurple,
                        onChanged: (val) {
                          setState(() {
                            _esForaneo = val;
                            if (_esForaneo) _selectedSector = null;
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                if (_esForaneo) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _estadoProcCtrl,
                          'Estado / Entidad Federal *',
                          icon: Icons.map_outlined,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _field(
                          _municipioProcCtrl,
                          'Municipio / Ciudad de Origen *',
                          icon: Icons.location_city_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ] else ...[
                  // Sector
                  DropdownButtonFormField<String>(
                    initialValue: _selectedSector,
                    hint: const Text('Seleccionar Sector / Comunidad...'),
                    decoration: const InputDecoration(
                      labelText: 'Sector / Comunidad *',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.map_outlined),
                    ),
                    items: _sectores
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedSector = v),
                    validator: (v) => (!_esForaneo && v == null) ? 'Seleccione sector' : null,
                  ),
                  const SizedBox(height: 12),
                ],

                // Calle y Número de casa
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _calleCtrl,
                        'Calle / Avenida',
                        icon: Icons.alt_route_outlined,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _field(
                        _numeroCasaCtrl,
                        'N° Casa / Apt.',
                        icon: Icons.home_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Punto de referencia
                _field(
                  _puntoRefCtrl,
                  'Punto de Referencia',
                  icon: Icons.location_searching_outlined,
                  maxLines: 2,
                ),
                const SizedBox(height: 20),

                // ─────────────────────────────────────────────
                // SECCIÓN 3: REPRESENTANTE (solo menores)
                // ─────────────────────────────────────────────
                if (_isMinor) ...[
                  _sectionHeader(
                    Icons.family_restroom,
                    'Representante / Tutor Legal *',
                  ),
                  const SizedBox(height: 12),

                  _field(
                    _cedRepCtrl,
                    'Cédula de Identidad del Representante *',
                    icon: Icons.badge_outlined,
                    required: true,
                    keyboardType: TextInputType.number,
                    onChanged: _onCedulaRepChanged,
                    suffixIcon: _buscandoRepresentante
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : null,
                  ),
                  if (_infoRepresentanteEncontrado != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF86EFAC)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle, size: 16, color: Color(0xFF16A34A)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Representante registrado: $_infoRepresentanteEncontrado',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF15803D)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _nom1RepCtrl,
                          'Primer Nombre *',
                          required: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: _field(_nom2RepCtrl, 'Segundo Nombre')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _ape1RepCtrl,
                          'Primer Apellido *',
                          required: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: _field(_ape2RepCtrl, 'Segundo Apellido')),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _sexoRep,
                          hint: const Text('Seleccionar Sexo...'),
                          decoration: const InputDecoration(
                            labelText: 'Sexo *',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'M',
                              child: Text('Masculino'),
                            ),
                            DropdownMenuItem(
                              value: 'F',
                              child: Text('Femenino'),
                            ),
                          ],
                          onChanged: (v) => setState(() => _sexoRep = v),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _field(
                          _parentescoCtrl,
                          'Parentesco * (Ej: Madre)',
                          required: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _telRepCtrl,
                          'Teléfono *',
                          icon: Icons.phone_outlined,
                          required: true,
                          keyboardType: TextInputType.phone,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _estadoCivilRep,
                          hint: const Text('Seleccionar Estado Civil...'),
                          decoration: const InputDecoration(
                            labelText: 'Estado Civil',
                            border: OutlineInputBorder(),
                          ),
                          items: _estadosCiviles
                              .map(
                                (e) =>
                                    DropdownMenuItem(value: e, child: Text(e)),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _estadoCivilRep = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  _field(_ocupRepCtrl, 'Ocupación del Representante'),
                  const SizedBox(height: 20),
                ],

                // ─────────────────────────────────────────────
                // SECCIÓN 4: DATOS CLÍNICOS
                // ─────────────────────────────────────────────
                _sectionHeader(Icons.local_hospital_outlined, 'Datos Clínicos'),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _pesoCtrl,
                        'Peso (kg)',
                        icon: Icons.monitor_weight_outlined,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _tipoSangre,
                        hint: const Text('Seleccionar Tipo de Sangre...'),
                        decoration: const InputDecoration(
                          labelText: 'Tipo de Sangre',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.bloodtype),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('No especificado'),
                          ),
                          ..._tiposSangre.map(
                            (t) => DropdownMenuItem(value: t, child: Text(t)),
                          ),
                        ],
                        onChanged: (v) => setState(() => _tipoSangre = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _field(
                  _alergiasCtrl,
                  'Alergias conocidas',
                  icon: Icons.warning_amber_outlined,
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                _field(
                  _enfermedadesCtrl,
                  'Enfermedades Crónicas',
                  icon: Icons.local_hospital_outlined,
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                _field(
                  _vacunasCtrl,
                  'Vacunas Previas',
                  icon: Icons.vaccines_outlined,
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                _field(
                  _discapacidadCtrl,
                  'Discapacidad (si aplica)',
                  icon: Icons.accessibility_new,
                ),
                const SizedBox(height: 12),
                _field(
                  _antecedentesFamCtrl,
                  'Antecedentes Familiares',
                  icon: Icons.family_restroom,
                  maxLines: 2,
                ),
                const SizedBox(height: 24),

                // ── Botones ──
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _crearPaciente,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D47A1),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                widget.paciente != null
                                    ? 'Actualizar'
                                    : 'Registrar',
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0D47A1).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF0D47A1).withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF0D47A1), size: 18),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Color(0xFF0D47A1),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    IconData? icon,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool required = false,
    String? requiredMsg,
    String? helperText,
    Widget? suffixIcon,
    void Function(String)? onChanged,
  }) {
    final isNumericOrEmail = keyboardType == TextInputType.number ||
        keyboardType == TextInputType.emailAddress ||
        keyboardType == TextInputType.phone;

    return TextFormField(
      textCapitalization: isNumericOrEmail
          ? TextCapitalization.none
          : TextCapitalization.characters,
      inputFormatters: isNumericOrEmail ? [] : [UpperCaseTextFormatter()],
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        border: const OutlineInputBorder(),
        prefixIcon: icon != null ? Icon(icon) : null,
        suffixIcon: suffixIcon,
      ),
      validator: required
          ? (v) => (v == null || v.trim().isEmpty)
                ? (requiredMsg ?? 'Campo requerido')
                : null
          : null,
    );
  }
}
