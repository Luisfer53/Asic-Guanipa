const express = require('express');
const router = express.Router();
const atencionesController = require('../controllers/atencionesController');
const { verifyToken, isMedicoOrAdmin } = require('../middleware/auth');

// Registrar atención completa (hoja de campo / jornada)
router.post('/atenciones/registrar-completo', [verifyToken, isMedicoOrAdmin], atencionesController.registrarCompleto);

// CRUD de Operativos de Salud / Jornadas Médicas
router.post('/atenciones/operativos', [verifyToken, isMedicoOrAdmin], atencionesController.crearOperativo);
router.get('/atenciones/operativos', [verifyToken], atencionesController.listarOperativos);
router.put('/atenciones/operativos/:id', [verifyToken, isMedicoOrAdmin], atencionesController.actualizarOperativo);
router.put('/atenciones/operativos/:id/estado', [verifyToken, isMedicoOrAdmin], atencionesController.cambiarEstadoOperativo);
router.post('/atenciones/operativos/:id/conciliar-retorno', [verifyToken], atencionesController.conciliarYFinalizarOperativo);
router.delete('/atenciones/operativos/:id', [verifyToken, isMedicoOrAdmin], atencionesController.eliminarOperativo);

// Personal Disponible para Jornadas / Inmunizaciones
router.get('/atenciones/personal-disponible', [verifyToken], atencionesController.listarPersonalDisponible);

// Centros de Salud
router.get('/atenciones/centros', [verifyToken], atencionesController.listarCentros);
router.post('/atenciones/centros', [verifyToken, isMedicoOrAdmin], atencionesController.crearCentro);

// Sectores de Guanipa (Entidades Geográficas)
router.get('/atenciones/sectores', [verifyToken], atencionesController.listarSectores);
router.post('/atenciones/sectores', [verifyToken, isMedicoOrAdmin], atencionesController.crearSector);

// Legacy
router.post('/atenciones', [verifyToken, isMedicoOrAdmin], atencionesController.registrarAtencionLegacy);

// Carga histórica de carnet de vacunación (vacunas aplicadas en otro establecimiento)
router.post('/atenciones/cargar-carnet-historico', [verifyToken, isMedicoOrAdmin], atencionesController.cargarCarnetHistorico);

module.exports = router;
