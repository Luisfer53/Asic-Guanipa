'use strict';

/**
 * Migración: Soporte para Pacientes Foráneos
 *
 * Agrega campos a la tabla pacientes para registrar procedencia
 * geográfica de pacientes que no son del municipio de Guanipa:
 * - es_foraneo: boolean — indica que el paciente es de otro municipio/estado
 * - municipio_procedencia: municipio de origen (texto libre)
 * - estado_procedencia: estado venezolano o país de origen
 * - pais_procedencia: si es extranjero
 *
 * 100% aditiva — no modifica ni elimina columnas existentes.
 */
module.exports = {
  async up(queryInterface, Sequelize) {
    const tableInfo = await queryInterface.describeTable('pacientes');

    const addIfMissing = async (col, def) => {
      if (!tableInfo[col]) {
        await queryInterface.addColumn('pacientes', col, def);
      }
    };

    await addIfMissing('es_foraneo', {
      type: Sequelize.BOOLEAN,
      allowNull: true,
      defaultValue: false,
      comment: 'true si el paciente es de otro municipio, estado o país'
    });

    await addIfMissing('municipio_procedencia', {
      type: Sequelize.STRING(100),
      allowNull: true,
      comment: 'Municipio de origen del paciente foráneo'
    });

    await addIfMissing('estado_procedencia', {
      type: Sequelize.STRING(100),
      allowNull: true,
      comment: 'Estado venezolano o país de origen'
    });

    await addIfMissing('pais_procedencia', {
      type: Sequelize.STRING(80),
      allowNull: true,
      defaultValue: 'Venezuela',
      comment: 'País de origen (para extranjeros)'
    });
  },

  async down(queryInterface) {
    const tableInfo = await queryInterface.describeTable('pacientes');
    for (const col of ['es_foraneo', 'municipio_procedencia', 'estado_procedencia', 'pais_procedencia']) {
      if (tableInfo[col]) await queryInterface.removeColumn('pacientes', col);
    }
  }
};
