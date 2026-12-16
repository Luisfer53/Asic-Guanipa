const db = require('../models');
const { sequelize, AtencionDiaria, ConsumoInsumo, LoteInsumo, Paciente, Persona, RegistroVacunacion, OperativoSalud, CentroSalud, SectorGuanipa, OperativoStock, ArticuloMedico, MovimientoInventario } = db;
const { semanaEpidemiologica } = require('../utils/formatters');
const { logAction } = require('../utils/auditLogger');

exports.registrarCompleto = async (req, res) => {
    const t = await sequelize.transaction();

    try {
        const { cedula, paciente, persona, atencion, consumos, vacunaciones } = req.body;
        const personaData = paciente || persona;

        if (!personaData || !atencion) {
            throw new Error('Los datos del paciente y de la atención son obligatorios');
        }

        const nombre = personaData.nombre || personaData.nombre1;
        const apellido = personaData.apellido || personaData.apellido1;
        const nombre2 = personaData.nombre2 || null;
        const apellido2 = personaData.apellido2 || null;
        const fecha_nacimiento = personaData.fecha_nacimiento;
        const sexo = personaData.sexo;
        const telefono = personaData.telefono;
        const direccion = personaData.direccion;

        const cedulaDoc = cedula || personaData.cedula || personaData.cedula_identidad || null;

        if (!nombre || !apellido || !sexo) {
            throw new Error('Nombre, apellido y sexo son obligatorios');
        }

        let pacienteRecord = null;
        let personaRecord = null;

        // 1. Buscar si ya existe por cédula
        if (cedulaDoc && cedulaDoc.trim()) {
            personaRecord = await db.Persona.findOne({
                where: { cedula_identidad: cedulaDoc.trim() },
                transaction: t
            });
            if (personaRecord) {
                pacienteRecord = await db.Paciente.findOne({
                    where: { id_persona: personaRecord.id_persona },
                    transaction: t
                });
            }
        }

        // Si no existe persona, crearla
        if (!personaRecord) {
            personaRecord = await db.Persona.create({
                cedula_identidad: cedulaDoc ? cedulaDoc.trim() : null,
                nombre1: nombre,
                nombre2: nombre2,
                apellido1: apellido,
                apellido2: apellido2,
                sexo: sexo.toUpperCase().startsWith('M') ? 'M' : 'F',
                fecha_nacimiento: fecha_nacimiento || null
            }, { transaction: t });

            if (telefono) {
                await db.Telefono.create({
                    id_persona: personaRecord.id_persona,
                    numero_telefono: telefono
                }, { transaction: t });
            }
        }

        // Si no existe paciente para esa persona, crearlo
        const esForaneo = personaData.es_foraneo || atencion.es_foraneo || req.body.es_foraneo || false;
        const munProc = personaData.municipio_procedencia || atencion.municipio_procedencia || req.body.municipio_procedencia || null;
        const estProc = personaData.estado_procedencia || atencion.estado_procedencia || req.body.estado_procedencia || null;
        const paisProc = personaData.pais_procedencia || atencion.pais_procedencia || req.body.pais_procedencia || 'Venezuela';

        if (!pacienteRecord) {
            pacienteRecord = await db.Paciente.create({
                id_persona: personaRecord.id_persona,
                fecha_registro: new Date(),
                peso: atencion.peso_kg || (vacunaciones && vacunaciones[0] && vacunaciones[0].peso) || null,
                es_foraneo: esForaneo === true || esForaneo === 'true' || false,
                municipio_procedencia: munProc && typeof munProc === 'string' ? munProc.trim() : null,
                estado_procedencia: estProc && typeof estProc === 'string' ? estProc.trim() : null,
                pais_procedencia: paisProc && typeof paisProc === 'string' ? paisProc.trim() : 'Venezuela'
            }, { transaction: t });
        } else if (esForaneo) {
            await pacienteRecord.update({
                es_foraneo: true,
                municipio_procedencia: munProc && typeof munProc === 'string' ? munProc.trim() : pacienteRecord.municipio_procedencia,
                estado_procedencia: estProc && typeof estProc === 'string' ? estProc.trim() : pacienteRecord.estado_procedencia,
                pais_procedencia: paisProc && typeof paisProc === 'string' ? paisProc.trim() : pacienteRecord.pais_procedencia
            }, { transaction: t });
        }

        // 2. Resolver centro de salud
        let idCentro = atencion.id_centro || null;
        if (!idCentro && atencion.guardia_centro) {
            const c = await db.CentroSalud.findOne({
                where: { nombre_centro: atencion.guardia_centro },
                transaction: t
            });
            if (c) idCentro = c.id_centro;
        }

        // Si la atención está asociada a una jornada, validar autorización del usuario
        if (atencion.id_operativo) {
            const op = await OperativoSalud.findByPk(atencion.id_operativo, { transaction: t });
            if (!op) {
                throw new Error(`La jornada seleccionada (ID ${atencion.id_operativo}) no existe.`);
            }
            if (['en_recepcion', 'finalizada', 'cancelada'].includes(op.estado)) {
                throw new Error(`La jornada "${op.nombre_operativo}" se encuentra en estado "${op.estado}". No se pueden registrar más atenciones en ella.`);
            }

            // Validar que el usuario que registra sea el responsable o un participante asignado
            const usuarioActual = req.user?.username || req.user?.nombre_usuario || '';
            let participantes = [];
            try {
                participantes = JSON.parse(op.personal_participante || '[]');
            } catch (_) {
                participantes = (op.personal_participante || '').split(',').map(s => s.trim());
            }
            if (!Array.isArray(participantes)) participantes = [participantes];

            const usernamesAutorizados = participantes.map(p => (typeof p === 'object' && p !== null ? p.username : p)).filter(Boolean);
            if (op.responsable) {
                usernamesAutorizados.push(op.responsable);
            }

            const esAdmin = req.user?.roles && req.user.roles.includes('Admin');
            const estaAutorizado = esAdmin || usernamesAutorizados.some(u => (u || '').toLowerCase() === usuarioActual.toLowerCase());

            if (!estaAutorizado) {
                throw new Error(`Acceso denegado: El usuario "${usuarioActual}" no está asignado como participante en la jornada "${op.nombre_operativo}". Solo el personal asignado puede registrar en ella.`);
            }
        }

        // 3. Crear registro de atención diaria (Consulta Médica o Inmunización)
        const fechaVisita = atencion.fecha_visita || atencion.fecha || new Date();
        const tipoAtencion = atencion.tipo_atencion || (vacunaciones && vacunaciones.length > 0 ? 'inmunizacion' : 'consulta_medica');
        const diagDefault = tipoAtencion === 'inmunizacion' ? 'Inmunización preventiva' : 'Consulta médica general';

        const nuevaAtencion = await AtencionDiaria.create({
            id_paciente: pacienteRecord.id_paciente,
            fecha_visita: fechaVisita,
            semana_epidemiologica: semanaEpidemiologica(fechaVisita) || 1,
            tipo_atencion: tipoAtencion,
            diagnostico_general: atencion.diagnostico_general || atencion.diagnostico || diagDefault,
            motivo_consulta: atencion.motivo_consulta || null,
            presion_arterial: atencion.presion_arterial || null,
            frecuencia_cardiaca: atencion.frecuencia_cardiaca ? parseInt(atencion.frecuencia_cardiaca, 10) : null,
            frecuencia_respiratoria: atencion.frecuencia_respiratoria ? parseInt(atencion.frecuencia_respiratoria, 10) : null,
            saturacion_oxigeno: atencion.saturacion_oxigeno ? parseInt(atencion.saturacion_oxigeno, 10) : null,
            temperatura: (atencion.temperatura !== undefined && atencion.temperatura !== '') ? parseFloat(atencion.temperatura) : null,
            peso: (atencion.peso !== undefined && atencion.peso !== '') ? parseFloat(atencion.peso) : (atencion.peso_kg ? parseFloat(atencion.peso_kg) : null),
            talla: (atencion.talla !== undefined && atencion.talla !== '') ? parseFloat(atencion.talla) : (atencion.talla_cm ? parseFloat(atencion.talla_cm) : null),
            tratamiento_indicado: atencion.tratamiento_indicado || atencion.tratamiento || null,
            observaciones: atencion.observaciones || null,
            id_centro: idCentro,
            id_operativo: atencion.id_operativo || null,
            id_usuario_registra: req.user?.id || 1
        }, { transaction: t });

        // Si se registró peso en la atención y el paciente no lo tenía, actualizarlo
        const pesoFinal = atencion.peso || atencion.peso_kg;
        if (pesoFinal && parseFloat(pesoFinal) > 0) {
            await pacienteRecord.update({ peso: parseFloat(pesoFinal) }, { transaction: t });
        }

        // 4. Registrar consumos de insumos y biológicos, descontar stock y asentar en el Kárdex
        const consumosConsolidados = [...(consumos || [])];
        if (vacunaciones && vacunaciones.length > 0) {
            for (const vac of vacunaciones) {
                const idLoteVac = vac.id_lote || vac.id_lote_insumo;
                if (!idLoteVac) continue;
                const yaExiste = consumosConsolidados.some(c => (c.id_lote_insumo || c.id_lote) == idLoteVac);
                if (!yaExiste) {
                    consumosConsolidados.push({ id_lote_insumo: idLoteVac, cantidad_usada: 1 });
                }
            }
        }

        if (consumosConsolidados.length > 0) {
            for (const consumo of consumosConsolidados) {
                const loteId = consumo.id_lote_insumo || consumo.id_lote;
                if (!loteId) continue;

                const lote = await LoteInsumo.findByPk(loteId, {
                    include: [{ model: ArticuloMedico, as: 'articulo' }],
                    transaction: t
                });
                if (!lote) {
                    throw new Error(`Lote con ID ${loteId} no encontrado.`);
                }
                const cant = parseInt(consumo.cantidad_usada, 10) || 1;

                if (nuevaAtencion.id_operativo) {
                    // Atención bajo una jornada u operativo: verificar si el lote está bloqueado en dicha jornada
                    const opStock = await OperativoStock.findOne({
                        where: {
                            id_operativo: nuevaAtencion.id_operativo,
                            id_lote_insumo: loteId
                        },
                        transaction: t
                    });

                    if (opStock) {
                        if (opStock.cantidad_remanente < cant) {
                            throw new Error(`Stock asignado a la jornada agotado para el lote ${lote.numero_lote}. Remanente: ${opStock.cantidad_remanente}, Requerido: ${cant}`);
                        }
                        await opStock.update({
                            cantidad_usada: opStock.cantidad_usada + cant,
                            cantidad_remanente: Math.max(0, opStock.cantidad_remanente - cant)
                        }, { transaction: t });

                        await lote.update({
                            stock_actual: Math.max(0, lote.stock_actual - cant),
                            stock_reservado: Math.max(0, (lote.stock_reservado || 0) - cant)
                        }, { transaction: t });
                    } else {
                        // El lote no está en el stock reservado del operativo, validar stock libre
                        const stockLibre = (lote.stock_actual || 0) - (lote.stock_reservado || 0);
                        if (stockLibre < cant) {
                            throw new Error(`Stock libre insuficiente para el lote ${lote.numero_lote}. Disponible: ${stockLibre}, Solicitado: ${cant}`);
                        }
                        await lote.update({
                            stock_actual: Math.max(0, lote.stock_actual - cant)
                        }, { transaction: t });
                    }
                } else {
                    // Atención regular en el CDI: solo puede consumir stock LIBRE (no reservado para jornadas)
                    const stockLibre = (lote.stock_actual || 0) - (lote.stock_reservado || 0);
                    if (stockLibre < cant) {
                        throw new Error(`Stock libre insuficiente para el lote ${lote.numero_lote}. Hay ${lote.stock_reservado || 0} unidades reservadas para jornadas de vacunación activas. Stock libre disponible: ${stockLibre}, Solicitado: ${cant}`);
                    }
                    await lote.update({
                        stock_actual: Math.max(0, lote.stock_actual - cant)
                    }, { transaction: t });
                }

                await ConsumoInsumo.create({
                    id_atencion: nuevaAtencion.id_atencion,
                    id_lote_insumo: loteId,
                    cantidad_usada: cant
                }, { transaction: t });

                // Registrar salida asistencial en el Kárdex de inventario (movimientos_inventario)
                const pacienteNombre = `${personaRecord?.nombre1 || nombre || ''} ${personaRecord?.apellido1 || apellido || ''}`.trim();
                const cedulaTxt = cedulaDoc ? ` (C.I. ${cedulaDoc})` : '';
                const tipoAtencionTxt = tipoAtencion === 'inmunizacion' ? 'Inmunización / PAI' : (tipoAtencion === 'consulta_medica' ? 'Consulta Médica' : tipoAtencion);
                const modalidadTxt = atencion.modalidad ? ` [${atencion.modalidad}]` : '';

                await MovimientoInventario.create({
                    id_lote_insumo: loteId,
                    id_centro: idCentro || 1,
                    tipo_movimiento: 'Salida Asistencial',
                    cantidad: cant,
                    justificacion: `Consumo clínico en ${tipoAtencionTxt}${modalidadTxt} — Paciente: ${pacienteNombre}${cedulaTxt} (Lote: ${lote.numero_lote || 'S/L'})`,
                    fecha_movimiento: fechaVisita ? new Date(fechaVisita) : new Date()
                }, { transaction: t });
            }
        }

        // 5. Registrar vacunaciones específicas (Fase 3)
        const vacs = vacunaciones || [];
        if (vacs && vacs.length > 0) {
            for (const vac of vacs) {
                const idLoteVac = vac.id_lote || vac.id_lote_insumo;
                if (!idLoteVac) continue;

                await RegistroVacunacion.create({
                    id_atencion: nuevaAtencion.id_atencion,
                    id_lote: idLoteVac,
                    id_esquema: vac.id_esquema || null,
                    dosis_aplicada: vac.dosis_aplicada || '1ra Dosis',
                    via_administracion: vac.via_administracion || null,
                    sitio_administracion: vac.sitio_administracion || null,
                    temperatura: vac.temperatura !== undefined ? vac.temperatura : null,
                    peso: vac.peso !== undefined ? vac.peso : null,
                    talla: vac.talla !== undefined ? vac.talla : null,
                    modalidad: vac.modalidad || atencion.guardia_modalidad || 'intramural'
                }, { transaction: t });

                // Si se tomó peso pediátrico y el paciente no tenía, actualizarlo
                if (vac.peso && vac.peso > 0) {
                    await pacienteRecord.update({ peso: vac.peso }, { transaction: t });
                }
            }
        }

        await t.commit();

        await logAction(
            req.user?.nombre_usuario || 'sistema',
            `Atención / Vacunación registrada: Paciente ID ${pacienteRecord.id_paciente}`,
            'atenciones_diarias',
            { id_atencion: nuevaAtencion.id_atencion, id_paciente: pacienteRecord.id_paciente }
        );

        res.status(201).json({
            success: true,
            message: 'Vacunación y atención registradas exitosamente',
            data: {
                paciente: pacienteRecord,
                atencion: nuevaAtencion
            }
        });

    } catch (error) {
        await t.rollback();
        console.error('Error al registrar atención y vacunación:', error);
        res.status(400).json({
            success: false,
            message: error.message || 'Error al registrar atención y vacunación',
            error: process.env.NODE_ENV === 'development' ? error : {}
        });
    }
};

exports.registrarPacienteLegacy = async (req, res) => {
    const {
        nombre, apellido, edad, fecha_nacimiento, sexo, cedula, telefono, direccion,
        nombre_representante, apellido_representante, cedula_representante, telefono_representante,
        direccion_representante, diagnostico, fecha
    } = req.body;

    let final_fecha_nacimiento = fecha_nacimiento;
    if (!final_fecha_nacimiento && edad !== undefined) {
        const today = new Date();
        final_fecha_nacimiento = new Date(today.getFullYear() - edad, today.getMonth(), today.getDate());
    }

    req.body = {
        cedula,
        paciente: {
            nombre, apellido, fecha_nacimiento: final_fecha_nacimiento, sexo, telefono, direccion,
            nombre_representante, apellido_representante, cedula_representante, telefono_representante,
            direccion_representante
        },
        atencion: {
            diagnostico: diagnostico || 'Consulta general',
            fecha: fecha || new Date()
        },
        consumos: []
    };

    return exports.registrarCompleto(req, res);
};

exports.registrarAtencionLegacy = async (req, res) => {
    const {
        paciente_id, id_paciente, diagnostico, diagnostico_general, edad_atencion, id_usuario_registra, consumos, fecha,
        tipo_atencion, motivo_consulta, presion_arterial, temperatura, frecuencia_cardiaca,
        frecuencia_respiratoria, saturacion_oxigeno, peso, talla, tratamiento_indicado, observaciones
    } = req.body;

    try {
        const targetId = paciente_id || id_paciente;
        if (!targetId) {
            return res.status(400).json({ success: false, message: 'Se requiere paciente_id o id_paciente' });
        }

        const paciente = await Paciente.findByPk(targetId, {
            include: [{ model: db.Persona, as: 'persona' }]
        });
        if (!paciente) {
            return res.status(404).json({ success: false, message: 'Paciente no encontrado' });
        }

        req.body = {
            cedula: paciente.persona?.cedula_identidad,
            paciente: {
                nombre: paciente.persona?.nombre1,
                apellido: paciente.persona?.apellido1,
                fecha_nacimiento: paciente.persona?.fecha_nacimiento,
                sexo: paciente.persona?.sexo,
                telefono: '',
                direccion: ''
            },
            atencion: {
                tipo_atencion: tipo_atencion || 'consulta_medica',
                motivo_consulta: motivo_consulta || null,
                presion_arterial: presion_arterial || null,
                temperatura: temperatura || null,
                frecuencia_cardiaca: frecuencia_cardiaca || null,
                frecuencia_respiratoria: frecuencia_respiratoria || null,
                saturacion_oxigeno: saturacion_oxigeno || null,
                peso: peso || null,
                talla: talla || null,
                diagnostico: diagnostico || diagnostico_general || 'Consulta general',
                tratamiento_indicado: tratamiento_indicado || null,
                observaciones: observaciones || null,
                fecha: fecha || new Date()
            },
            consumos: consumos || []
        };

        return exports.registrarCompleto(req, res);
    } catch (error) {
        return res.status(500).json({ success: false, message: error.message });
    }
};

exports.listarOperativos = async (req, res) => {
    try {
        const { estado, modalidad } = req.query;
        const where = {};
        if (estado) where.estado = estado;
        if (modalidad) where.modalidad = modalidad;

        const ops = await OperativoSalud.findAll({
            where,
            include: [
                { model: CentroSalud, as: 'centroOrganizador', attributes: ['id_centro', 'nombre_centro'] },
                {
                    model: OperativoStock,
                    as: 'stockBloqueado',
                    include: [{
                        model: LoteInsumo,
                        as: 'lote',
                        include: [{ model: ArticuloMedico, as: 'articulo' }]
                    }]
                }
            ],
            order: [['fecha_operativo', 'DESC']]
        });
        res.json({ success: true, data: ops });
    } catch (err) {
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.crearOperativo = async (req, res) => {
    const t = await sequelize.transaction();
    try {
        const {
            nombre,
            nombre_operativo,
            fecha_operativo,
            fecha_inicio,
            fecha_fin,
            descripcion,
            id_centro_organizador,
            modalidad,
            sector_comunidad,
            responsable,
            personal_participante,
            estado,
            lotes_bloqueados
        } = req.body;

        const nombreFinal = nombre_operativo || nombre;
        if (!nombreFinal || !nombreFinal.trim()) {
            throw new Error('El nombre de la jornada/operativo es obligatorio');
        }

        let personalFinal = personal_participante;
        if (Array.isArray(personal_participante)) {
            personalFinal = JSON.stringify(personal_participante);
        } else if (personal_participante && typeof personal_participante === 'object') {
            personalFinal = JSON.stringify([personal_participante]);
        }

        const op = await OperativoSalud.create({
            nombre_operativo: nombreFinal.trim(),
            fecha_operativo: fecha_operativo || fecha_inicio || new Date(),
            fecha_fin: fecha_fin || null,
            descripcion: descripcion || null,
            id_centro_organizador: id_centro_organizador || 1,
            modalidad: modalidad || 'intramural',
            sector_comunidad: sector_comunidad || null,
            responsable: responsable || null,
            personal_participante: personalFinal || null,
            estado: estado || 'planificada'
        }, { transaction: t });

        // Procesar bloqueo de stock para esta jornada
        if (lotes_bloqueados && Array.isArray(lotes_bloqueados) && lotes_bloqueados.length > 0) {
            for (const item of lotes_bloqueados) {
                const loteId = item.id_lote_insumo || item.id_lote;
                const cant = parseInt(item.cantidad || item.cantidad_bloqueada, 10);
                if (!loteId || isNaN(cant) || cant <= 0) continue;

                const lote = await LoteInsumo.findByPk(loteId, {
                    include: [{ model: ArticuloMedico, as: 'articulo' }],
                    transaction: t
                });
                if (!lote) {
                    throw new Error(`Lote ID ${loteId} no encontrado para bloquear stock.`);
                }

                const stockLibre = (lote.stock_actual || 0) - (lote.stock_reservado || 0);
                if (stockLibre < cant) {
                    const artNom = lote.articulo?.nombre_articulo || 'Insumo';
                    throw new Error(`Stock libre insuficiente para el lote ${lote.numero_lote} (${artNom}). Disponible para reservar: ${stockLibre}, Solicitado: ${cant}`);
                }

                // Bloquear en el lote
                await lote.update({
                    stock_reservado: (lote.stock_reservado || 0) + cant
                }, { transaction: t });

                // Crear registro en OperativoStock
                await OperativoStock.create({
                    id_operativo: op.id_operativo,
                    id_lote_insumo: loteId,
                    cantidad_bloqueada: cant,
                    cantidad_usada: 0,
                    cantidad_remanente: cant
                }, { transaction: t });
            }
        }

        await t.commit();

        await logAction(
            req.user?.nombre_usuario || req.user?.username || 'sistema',
            `Creación de jornada (${op.modalidad}): ${op.nombre_operativo}`,
            'operativos_salud',
            { id_operativo: op.id_operativo, lotes_bloqueados: lotes_bloqueados?.length || 0 }
        );

        const opCompleto = await OperativoSalud.findByPk(op.id_operativo, {
            include: [
                { model: CentroSalud, as: 'centroOrganizador' },
                {
                    model: OperativoStock,
                    as: 'stockBloqueado',
                    include: [{
                        model: LoteInsumo,
                        as: 'lote',
                        include: [{ model: ArticuloMedico, as: 'articulo' }]
                    }]
                }
            ]
        });

        res.status(201).json({ success: true, message: 'Jornada creada y stock bloqueado exitosamente', data: opCompleto });
    } catch (err) {
        await t.rollback();
        console.error('Error al crear operativo con stock bloqueado:', err);
        res.status(400).json({ success: false, message: err.message || 'Error al crear jornada' });
    }
};

exports.cambiarEstadoOperativo = async (req, res) => {
    const t = await sequelize.transaction();
    try {
        const { id } = req.params;
        const { estado } = req.body; // 'planificada', 'activa', 'en_recepcion', 'finalizada', 'cancelada'

        if (!['planificada', 'activa', 'en_recepcion', 'finalizada', 'cancelada'].includes(estado)) {
            throw new Error('Estado inválido. Valores permitidos: planificada, activa, en_recepcion, finalizada, cancelada');
        }

        const op = await OperativoSalud.findByPk(id, {
            include: [{ model: OperativoStock, as: 'stockBloqueado' }],
            transaction: t
        });

        if (!op) {
            throw new Error('Jornada/Operativo no encontrado');
        }

        // Si se cancela directamente (o finaliza por vía legacy), liberar remanentes del stock reservado al inventario general
        // NOTA: Si pasa a 'en_recepcion', NO se libera el stock todavía; se mantiene bloqueado hasta el conteo físico en almacén.
        if (['finalizada', 'cancelada'].includes(estado) && op.estado !== estado) {
            if (op.stockBloqueado && op.stockBloqueado.length > 0) {
                for (const item of op.stockBloqueado) {
                    if (item.cantidad_remanente > 0) {
                        const lote = await LoteInsumo.findByPk(item.id_lote_insumo, { transaction: t });
                        if (lote) {
                            const nuevoReservado = Math.max(0, (lote.stock_reservado || 0) - item.cantidad_remanente);
                            await lote.update({ stock_reservado: nuevoReservado }, { transaction: t });
                        }
                        await item.update({ cantidad_remanente: 0 }, { transaction: t });
                    }
                }
            }
        }

        await op.update({
            estado,
            fecha_fin: ['en_recepcion', 'finalizada', 'cancelada'].includes(estado) ? new Date() : op.fecha_fin
        }, { transaction: t });

        await t.commit();

        await logAction(
            req.user?.nombre_usuario || req.user?.username || 'sistema',
            `Cambio de estado de jornada #${id} a: ${estado}`,
            'operativos_salud',
            { id_operativo: id, nuevo_estado: estado }
        );

        res.json({ success: true, message: `Jornada marcada como ${estado}`, data: op });
    } catch (err) {
        await t.rollback();
        res.status(400).json({ success: false, message: err.message });
    }
};

// ─────────────────────────────────────────────────────────────────────────────
// CONCILIACIÓN FÍSICA Y RETORNO DE JORNADA (RECEPCIÓN DE ALMACÉN)
// ─────────────────────────────────────────────────────────────────────────────
exports.conciliarYFinalizarOperativo = async (req, res) => {
    const t = await sequelize.transaction();
    try {
        const { id } = req.params;
        const { items, observaciones_generales, metodo_disposicion_descartes } = req.body;

        const op = await OperativoSalud.findByPk(id, {
            include: [{
                model: OperativoStock,
                as: 'stockBloqueado',
                include: [{
                    model: LoteInsumo,
                    as: 'lote',
                    include: [{ model: ArticuloMedico, as: 'articulo' }]
                }]
            }],
            transaction: t
        });

        if (!op) {
            await t.rollback();
            return res.status(404).json({ success: false, message: 'Jornada no encontrada' });
        }

        if (op.estado === 'finalizada') {
            await t.rollback();
            return res.status(400).json({ success: false, message: 'Esta jornada ya fue conciliada y finalizada anteriormente' });
        }

        // Validar permisos: Admin, Inventario o Responsable del operativo
        const roles = (req.user?.roles || []).map(r => typeof r === 'string' ? r.toLowerCase() : (r.nombre_rol || '').toLowerCase());
        const esAdminOInventario = roles.some(r => r.includes('admin') || r.includes('inventario'));
        const usuarioActual = (req.user?.username || req.user?.nombre_usuario || '').toLowerCase().trim();
        const esResponsable = op.responsable && op.responsable.toLowerCase().trim() === usuarioActual;

        if (!esAdminOInventario && !esResponsable) {
            await t.rollback();
            return res.status(403).json({
                success: false,
                message: 'Acceso denegado: Se requiere rol de Administrador, Inventario o ser el Responsable asignado para verificar el retorno de la jornada'
            });
        }

        const actaNumero = `ACTA-RET-${op.id_operativo}-${Date.now().toString().slice(-6)}`;
        const actaDescarteNumero = `ACTA-DESC-JRN-${op.id_operativo}-${Date.now().toString().slice(-6)}`;
        let totalDevueltoBueno = 0;
        let totalDescartes = 0;
        let totalFaltantes = 0;
        let equiposDefectuosos = 0;

        const itemsMap = new Map();
        if (items && Array.isArray(items)) {
            items.forEach(it => {
                const key = it.id_operativo_stock || it.id_lote_insumo;
                if (key) itemsMap.set(Number(key), it);
            });
        }

        for (const stockItem of op.stockBloqueado) {
            const inputData = itemsMap.get(Number(stockItem.id_operativo_stock)) || itemsMap.get(Number(stockItem.id_lote_insumo));
            const lote = stockItem.lote;
            const remanenteTeorico = Math.max(0, stockItem.cantidad_remanente);

            // Valores ingresados en la mesa de recepción
            const devueltoBueno = inputData !== undefined
                ? Math.max(0, parseInt(inputData.cantidad_devuelta_buena || 0, 10))
                : remanenteTeorico;
            const descartes = inputData !== undefined
                ? Math.max(0, parseInt(inputData.cantidad_descarte || 0, 10))
                : 0;
            const faltantes = inputData !== undefined
                ? Math.max(0, parseInt(inputData.cantidad_faltante || 0, 10))
                : 0;
            const estadoEquipo = inputData?.estado_equipo || 'no_aplica';
            const obsItem = inputData?.observaciones_retorno || inputData?.observaciones || null;

            totalDevueltoBueno += devueltoBueno;
            totalDescartes += descartes;
            totalFaltantes += faltantes;
            if (estadoEquipo === 'defectuoso') equiposDefectuosos++;

            if (lote) {
                // 1. Lo que sale de la reserva de la jornada: lo devuelto sano + descartes + faltantes
                const sumaLiberarReserva = devueltoBueno + descartes + faltantes;
                const nuevoReservado = Math.max(0, (lote.stock_reservado || 0) - sumaLiberarReserva);

                // 2. Descartes (vacunas rotas, pérdida de frío, ampollas quebradas):
                // Se descuentan de stock_actual porque ya no existen físicamente en inventario útil
                let nuevoStockActual = lote.stock_actual;

                if (descartes > 0) {
                    nuevoStockActual = Math.max(0, nuevoStockActual - descartes);
                    // Crear movimiento oficial de Descarte en el Kárdex (RF-10)
                    await MovimientoInventario.create({
                        id_lote_insumo: lote.id_lote_insumo,
                        id_centro: lote.id_centro || op.id_centro_organizador || 1,
                        tipo_movimiento: 'Descarte',
                        cantidad: descartes,
                        numero_acta_descarte: actaDescarteNumero,
                        justificacion: `Descarte de biológico/insumo en retorno de Jornada "${op.nombre_operativo}". Motivo: ${obsItem || 'Avería o pérdida de cadena de frío en campo'}`,
                        fecha_movimiento: new Date()
                    }, { transaction: t });
                }

                // 3. Faltantes (pérdidas / no justificados):
                // Se descuentan de stock_actual con asentamiento en Kárdex
                if (faltantes > 0) {
                    nuevoStockActual = Math.max(0, nuevoStockActual - faltantes);
                    await MovimientoInventario.create({
                        id_lote_insumo: lote.id_lote_insumo,
                        id_centro: lote.id_centro || op.id_centro_organizador || 1,
                        tipo_movimiento: 'Salida',
                        cantidad: faltantes,
                        justificacion: `Merma/Faltante en retorno de Jornada "${op.nombre_operativo}". Observación: ${obsItem || 'No devuelto al almacén'}`,
                        fecha_movimiento: new Date()
                    }, { transaction: t });
                }

                // 4. Equipo Médico defectuoso/averiado
                if (estadoEquipo === 'defectuoso') {
                    await MovimientoInventario.create({
                        id_lote_insumo: lote.id_lote_insumo,
                        id_centro: lote.id_centro || op.id_centro_organizador || 1,
                        tipo_movimiento: 'Ajuste',
                        cantidad: devueltoBueno,
                        justificacion: `Equipo retornado DEFECTUOSO de Jornada "${op.nombre_operativo}". Novedad: ${obsItem || 'Dañado en transporte/uso, requiere revisión técnica'}`,
                        fecha_movimiento: new Date()
                    }, { transaction: t });
                }

                await lote.update({
                    stock_reservado: nuevoReservado,
                    stock_actual: nuevoStockActual
                }, { transaction: t });
            }

            // Actualizar el renglón de OperativoStock
            await stockItem.update({
                cantidad_devuelta_buena: devueltoBueno,
                cantidad_descarte: descartes,
                cantidad_faltante: faltantes,
                estado_equipo: estadoEquipo,
                observaciones_retorno: obsItem,
                cantidad_remanente: 0
            }, { transaction: t });
        }

        // Actualizar la jornada a 'finalizada' con datos de recepción
        await op.update({
            estado: 'finalizada',
            fecha_fin: new Date(),
            fecha_retorno: new Date(),
            id_usuario_recibe: req.user?.id || req.user?.id_serial || 1,
            nombre_usuario_recibe: req.user?.nombre_usuario || req.user?.username || 'sistema',
            acta_retorno_numero: actaNumero,
            observaciones_retorno: observaciones_generales || null
        }, { transaction: t });

        await t.commit();

        await logAction(
            req.user?.nombre_usuario || req.user?.username || 'sistema',
            `Recepción física de jornada #${id} (${op.nombre_operativo}): ${totalDevueltoBueno} sanos, ${totalDescartes} descartes, ${totalFaltantes} faltantes`,
            'operativos_salud',
            { id_operativo: id, acta_retorno_numero: actaNumero, totalDevueltoBueno, totalDescartes, totalFaltantes, equiposDefectuosos }
        );

        res.json({
            success: true,
            message: `Recepción y conciliación completada con éxito. Acta #${actaNumero}`,
            data: {
                acta_retorno_numero: actaNumero,
                acta_descarte_numero: totalDescartes > 0 ? actaDescarteNumero : null,
                total_devuelto_bueno: totalDevueltoBueno,
                total_descartes: totalDescartes,
                total_faltantes: totalFaltantes,
                equipos_defectuosos: equiposDefectuosos,
                operativo: op
            }
        });

    } catch (err) {
        await t.rollback();
        console.error('Error al conciliar retorno de operativo:', err);
        res.status(400).json({ success: false, message: err.message || 'Error al procesar el retorno de la jornada' });
    }
};

exports.actualizarOperativo = async (req, res) => {
    try {
        const op = await OperativoSalud.findByPk(req.params.id);
        if (!op) return res.status(404).json({ success: false, message: 'Operativo no encontrado' });
        await op.update(req.body);
        res.json({ success: true, data: op });
    } catch (err) {
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.eliminarOperativo = async (req, res) => {
    const t = await sequelize.transaction();
    try {
        const op = await OperativoSalud.findByPk(req.params.id, {
            include: [{ model: OperativoStock, as: 'stockBloqueado' }],
            transaction: t
        });
        if (!op) return res.status(404).json({ success: false, message: 'Operativo no encontrado' });

        // Si tenía stock bloqueado remanente, liberarlo
        if (op.stockBloqueado && op.stockBloqueado.length > 0) {
            for (const item of op.stockBloqueado) {
                if (item.cantidad_remanente > 0) {
                    const lote = await LoteInsumo.findByPk(item.id_lote_insumo, { transaction: t });
                    if (lote) {
                        const nuevoReservado = Math.max(0, (lote.stock_reservado || 0) - item.cantidad_remanente);
                        await lote.update({ stock_reservado: nuevoReservado }, { transaction: t });
                    }
                }
            }
        }

        await op.destroy({ transaction: t });
        await t.commit();

        res.json({ success: true, message: 'Operativo eliminado y stock remanente liberado' });
    } catch (err) {
        await t.rollback();
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.listarCentros = async (req, res) => {
    try {
        const centros = await CentroSalud.findAll();
        res.json({ success: true, data: centros });
    } catch (err) {
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.crearCentro = async (req, res) => {
    try {
        const { nombre_centro, es_puesto_activo } = req.body;
        const centro = await CentroSalud.create({ nombre_centro, es_puesto_activo: es_puesto_activo !== false });
        res.status(201).json({ success: true, data: centro });
    } catch (err) {
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.listarSectores = async (req, res) => {
    try {
        const sectores = await SectorGuanipa.findAll();
        res.json({ success: true, data: sectores });
    } catch (err) {
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.crearSector = async (req, res) => {
    try {
        const { nombre_sector } = req.body;
        const sector = await SectorGuanipa.create({ nombre_sector });
        res.status(201).json({ success: true, data: sector });
    } catch (err) {
        res.status(500).json({ success: false, message: err.message });
    }
};

exports.listarPersonalDisponible = async (req, res) => {
    try {
        const ROLES_PERMITIDOS = ['Admin', 'Médico', 'Medico', 'Enfermería', 'Inmunizador', 'Epidemiólogo'];
        
        const usuarios = await db.Usuario.findAll({
            where: { activo: true },
            include: [
                {
                    model: db.Persona,
                    as: 'persona',
                    attributes: ['id_persona', 'nombre1', 'nombre2', 'apellido1', 'apellido2', 'cedula_identidad']
                },
                {
                    model: db.Role,
                    as: 'roles',
                    attributes: ['id_serial', 'nombre_rol'],
                    through: { attributes: [] }
                }
            ],
            order: [['nombre_usuario', 'ASC']]
        });

        const ROLES_NORMALIZADOS = ['admin', 'medico', 'enfermeria', 'inmunizador', 'epidemiologo'];
        const personal = usuarios.filter(u => {
            const userRoles = (u.roles || []).map(r => (r.nombre_rol || '').normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim());
            return userRoles.some(r => ROLES_NORMALIZADOS.includes(r));
        }).map(u => {
            const p = u.persona || {};
            const nom1 = p.nombre1 || '';
            const ape1 = p.apellido1 || '';
            const nombreCompleto = (nom1 + ' ' + ape1).trim() || u.nombre_usuario;
            return {
                id_usuario: u.id_serial,
                username: u.nombre_usuario,
                nombre_completo: nombreCompleto,
                cedula: p.cedula_identidad || '',
                roles: (u.roles || []).map(r => r.nombre_rol)
            };
        });

        res.json({ success: true, count: personal.length, data: personal });
    } catch (err) {
        console.error('Error al listar personal disponible:', err);
        res.status(500).json({ success: false, message: err.message });
    }
};

// ─────────────────────────────────────────────────────────────────────────────
// CARGA HISTÓRICA DE CARNET DE VACUNACIÓN
// Registra vacunas aplicadas en OTRO establecimiento o con fecha anterior,
// sin descontar stock del inventario. Fuente: 'historico'
// ─────────────────────────────────────────────────────────────────────────────
exports.cargarCarnetHistorico = async (req, res) => {
    const t = await sequelize.transaction();
    try {
        const { id_paciente, vacunas } = req.body;

        // Validaciones básicas
        if (!id_paciente) {
            await t.rollback();
            return res.status(400).json({ success: false, message: 'Se requiere id_paciente' });
        }
        if (!vacunas || !Array.isArray(vacunas) || vacunas.length === 0) {
            await t.rollback();
            return res.status(400).json({ success: false, message: 'Se requiere al menos una vacuna en el array "vacunas"' });
        }

        // Verificar que el paciente existe
        const pacienteRecord = await Paciente.findByPk(id_paciente, {
            include: [{ model: db.Persona, as: 'persona' }],
            transaction: t
        });
        if (!pacienteRecord) {
            await t.rollback();
            return res.status(404).json({ success: false, message: 'Paciente no encontrado' });
        }

        const registradas = [];
        const errores = [];

        for (const vac of vacunas) {
            try {
                // Cada vacuna puede venir con:
                //  - nombre_vacuna: nombre del catálogo PAI (para buscar id_esquema)
                //  - nombre_vacuna_libre: texto libre si no está en catálogo
                //  - dosis_aplicada: "1ra Dosis", "2da Dosis", "Refuerzo", etc.
                //  - fecha_aplicacion: YYYY-MM-DD (fecha en que fue aplicada)
                //  - establecimiento_origen: "CDI Maturín", "Ambulatorio Rural Los Pinos"

                const fechaAplicacion = vac.fecha_aplicacion || null;
                const establecimiento = vac.establecimiento_origen || 'Establecimiento no especificado';
                const dosisLabel = vac.dosis_aplicada || '1ra Dosis';

                // Intentar encontrar el esquema PAI correspondiente
                let idEsquema = vac.id_esquema || null;
                if (!idEsquema && vac.nombre_vacuna) {
                    // Buscar por nombre de vacuna en el catálogo
                    const esquema = await db.sequelize.query(
                        `SELECT e.id_esquema FROM esquemas_dosificacion e
                         JOIN vacunas v ON e.id_vacuna = v.id_vacuna
                         WHERE (LOWER(v.nombre_vacuna) LIKE LOWER($1) OR LOWER(v.nombre_comercial) LIKE LOWER($1))
                           AND LOWER(e.etiqueta_dosis) = LOWER($2)
                         LIMIT 1`,
                        {
                            bind: [`%${vac.nombre_vacuna}%`, dosisLabel],
                            type: db.Sequelize.QueryTypes.SELECT,
                            transaction: t
                        }
                    );
                    if (esquema && esquema.length > 0) {
                        idEsquema = esquema[0].id_esquema;
                    }
                }

                // Crear atención histórica (una por vacuna, o agrupar por fecha)
                // Usamos una sola atención por grupo de vacunas con la misma fecha+establecimiento
                // Si la fecha es distinta, se crea una atención diferente
                const fechaVisita = fechaAplicacion ? new Date(fechaAplicacion) : new Date();
                const diagHistorico = `Registro histórico de vacunación — ${establecimiento}`;

                // Buscar si ya existe una atención histórica para este paciente, fecha y establecimiento
                let atencionHistorica = await AtencionDiaria.findOne({
                    where: {
                        id_paciente: id_paciente,
                        tipo_atencion: 'inmunizacion',
                        fuente_registro: 'historico',
                        fecha_visita: fechaVisita,
                        diagnostico_general: diagHistorico
                    },
                    transaction: t
                });

                if (!atencionHistorica) {
                    atencionHistorica = await AtencionDiaria.create({
                        id_paciente: id_paciente,
                        fecha_visita: fechaVisita,
                        semana_epidemiologica: semanaEpidemiologica(fechaVisita) || 1,
                        tipo_atencion: 'inmunizacion',
                        diagnostico_general: diagHistorico,
                        fuente_registro: 'historico',
                        id_usuario_registra: req.user?.id || 1
                    }, { transaction: t });
                }

                // Registrar la vacuna histórica (SIN descontar stock)
                const registro = await RegistroVacunacion.create({
                    id_atencion: atencionHistorica.id_atencion,
                    id_lote: vac.id_lote || null,          // null si no hay lote (externo)
                    id_esquema: idEsquema,
                    dosis_aplicada: dosisLabel,
                    via_administracion: vac.via_administracion || null,
                    sitio_administracion: vac.sitio_administracion || null,
                    modalidad: 'historico',
                    fuente_registro: 'historico',
                    establecimiento_origen: establecimiento,
                    fecha_aplicacion: fechaAplicacion,
                    nombre_vacuna_libre: vac.nombre_vacuna_libre || vac.nombre_vacuna || null
                }, { transaction: t });

                registradas.push({
                    id_vacunacion: registro.id_vacunacion,
                    nombre_vacuna: vac.nombre_vacuna_libre || vac.nombre_vacuna || 'Sin nombre',
                    dosis_aplicada: dosisLabel,
                    fecha_aplicacion: fechaAplicacion,
                    establecimiento_origen: establecimiento
                });

            } catch (vacError) {
                console.error('[cargarCarnetHistorico] Error en vacuna individual:', vacError.message);
                errores.push({
                    vacuna: vac.nombre_vacuna_libre || vac.nombre_vacuna || 'Desconocida',
                    error: vacError.message
                });
            }
        }

        if (registradas.length === 0 && errores.length > 0) {
            await t.rollback();
            return res.status(400).json({
                success: false,
                message: `No se pudo registrar ninguna vacuna: ${errores[0].error}`,
                data: { registradas, errores }
            });
        }

        await t.commit();

        await logAction(
            req.user?.nombre_usuario || 'sistema',
            `Carga histórica de carnet: ${registradas.length} vacunas para Paciente ID ${id_paciente}`,
            'registro_vacunacion',
            { id_paciente, registradas: registradas.length, errores: errores.length }
        );

        res.status(201).json({
            success: true,
            message: `${registradas.length} vacuna(s) históricas registradas exitosamente`,
            data: { registradas, errores }
        });

    } catch (error) {
        await t.rollback();
        console.error('[cargarCarnetHistorico] Error general:', error);
        res.status(400).json({
            success: false,
            message: error.message || 'Error al cargar historial de vacunación',
        });
    }
};
