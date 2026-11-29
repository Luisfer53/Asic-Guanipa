'use strict';

/** @type {import('sequelize-cli').Migration} */
module.exports = {
  async up(queryInterface, Sequelize) {
    // 1. Columnas de recepción y retorno en operativos_salud
    const opDesc = await queryInterface.describeTable('operativos_salud');
    
    const addIfMissingOp = async (col, def) => {
      if (!opDesc[col]) {
        await queryInterface.addColumn('operativos_salud', col, def);
      }
    };

    await addIfMissingOp('fecha_retorno', {
      type: Sequelize.DATE,
      allowNull: true,
      comment: 'Fecha y hora en que se realiza la recepción física de la jornada'
    });

    await addIfMissingOp('id_usuario_recibe', {
      type: Sequelize.INTEGER,
      allowNull: true,
      comment: 'ID del usuario de inventario/admin que recibe y verifica el retorno'
    });

    await addIfMissingOp('nombre_usuario_recibe', {
      type: Sequelize.STRING(150),
      allowNull: true,
      comment: 'Nombre del usuario que verificó el retorno físico'
    });

    await addIfMissingOp('acta_retorno_numero', {
      type: Sequelize.STRING(50),
      allowNull: true,
      comment: 'Número oficial de acta de retorno / conciliación'
    });

    await addIfMissingOp('observaciones_retorno', {
      type: Sequelize.TEXT,
      allowNull: true,
      comment: 'Observaciones generales del cierre y retorno de la jornada'
    });

    // 2. Columnas de conciliación física por cada renglón en operativos_stock
    const stockDesc = await queryInterface.describeTable('operativos_stock');

    const addIfMissingStock = async (col, def) => {
      if (!stockDesc[col]) {
        await queryInterface.addColumn('operativos_stock', col, def);
      }
    };

    await addIfMissingStock('cantidad_devuelta_buena', {
      type: Sequelize.INTEGER,
      allowNull: false,
      defaultValue: 0,
      comment: 'Cantidad física verificada en buen estado que retorna al almacén'
    });

    await addIfMissingStock('cantidad_descarte', {
      type: Sequelize.INTEGER,
      allowNull: false,
      defaultValue: 0,
      comment: 'Cantidad averiada / dañada / pérdida de cadena de frío que va a descarte biológico'
    });

    await addIfMissingStock('cantidad_faltante', {
      type: Sequelize.INTEGER,
      allowNull: false,
      defaultValue: 0,
      comment: 'Cantidad no justificada o extraviada en campo'
    });

    await addIfMissingStock('estado_equipo', {
      type: Sequelize.STRING(50),
      allowNull: true,
      defaultValue: 'no_aplica',
      comment: 'operativo | defectuoso | extraviado | no_aplica'
    });

    await addIfMissingStock('observaciones_retorno', {
      type: Sequelize.TEXT,
      allowNull: true,
      comment: 'Detalle de averías, daños o justificación de faltantes'
    });
  },

  async down(queryInterface) {
    const opDesc = await queryInterface.describeTable('operativos_salud');
    for (const col of ['fecha_retorno', 'id_usuario_recibe', 'nombre_usuario_recibe', 'acta_retorno_numero', 'observaciones_retorno']) {
      if (opDesc[col]) await queryInterface.removeColumn('operativos_salud', col);
    }

    const stockDesc = await queryInterface.describeTable('operativos_stock');
    for (const col of ['cantidad_devuelta_buena', 'cantidad_descarte', 'cantidad_faltante', 'estado_equipo', 'observaciones_retorno']) {
      if (stockDesc[col]) await queryInterface.removeColumn('operativos_stock', col);
    }
  }
};
