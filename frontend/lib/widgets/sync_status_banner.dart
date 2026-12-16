import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:asis_guanipa_frontend/providers/sync_provider.dart';

class SyncStatusBanner extends StatelessWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();

    return Consumer<SyncProvider>(
      builder: (context, sync, _) {
        if (sync.isOnline && sync.pendingCount == 0 && !sync.isSyncing) {
          return const SizedBox.shrink();
        }

        final Color bgColor = !sync.isOnline
            ? Colors.amber.shade800
            : (sync.isSyncing ? Colors.blue.shade700 : Colors.deepOrange.shade700);

        final IconData icon = !sync.isOnline
            ? Icons.cloud_off_rounded
            : (sync.isSyncing ? Icons.sync_rounded : Icons.cloud_upload_rounded);

        String text;
        if (sync.isSyncing) {
          text = 'Sincronizando ${sync.pendingCount} registro(s) con el servidor...';
        } else if (!sync.isOnline) {
          text = sync.pendingCount > 0
              ? 'Modo Offline • ${sync.pendingCount} registro(s) guardado(s) localmente'
              : 'Modo Offline • Trabajando sin conexión a internet';
        } else {
          text = 'Conexión restaurada • ${sync.pendingCount} registro(s) pendiente(s)';
        }

        return Material(
          color: bgColor,
          elevation: 2,
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: () => _showQueueDialog(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  children: [
                    Icon(icon, color: Colors.white, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (sync.isOnline && sync.pendingCount > 0 && !sync.isSyncing)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => sync.syncNow(),
                        icon: const Icon(Icons.sync_rounded, size: 14),
                        label: const Text('Sincronizar', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      )
                    else
                      const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 16),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showQueueDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => const _SyncQueueDialog(),
    );
  }
}

class _SyncQueueDialog extends StatelessWidget {
  const _SyncQueueDialog();

  @override
  Widget build(BuildContext context) {
    return Consumer<SyncProvider>(
      builder: (context, sync, _) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                sync.isOnline ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                color: sync.isOnline ? Colors.green.shade700 : Colors.amber.shade800,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Cola de Sincronización Offline',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            height: 320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: sync.isOnline ? Colors.green.shade50 : Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sync.isOnline ? Colors.green.shade200 : Colors.amber.shade300,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        sync.isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                        size: 18,
                        color: sync.isOnline ? Colors.green.shade800 : Colors.amber.shade900,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sync.isOnline
                              ? 'Conectado al servidor. Los registros pendientes se envían automáticamente.'
                              : 'Sin conexión. Sus atenciones y jornadas se guardan en este dispositivo.',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: sync.queue.isEmpty
                      ? const Center(
                          child: Text(
                            'No hay registros pendientes por sincronizar.',
                            style: TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          itemCount: sync.queue.length,
                          separatorBuilder: (_, _) => const Divider(height: 12),
                          itemBuilder: (_, i) {
                            final op = sync.queue[i];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: op.ultimoError != null
                                    ? Colors.red.shade100
                                    : Colors.blue.shade100,
                                child: Icon(
                                  op.ultimoError != null
                                      ? Icons.error_outline_rounded
                                      : Icons.schedule_send_rounded,
                                  size: 16,
                                  color: op.ultimoError != null
                                      ? Colors.red.shade800
                                      : Colors.blue.shade800,
                                ),
                              ),
                              title: Text(
                                op.descripcion,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                              subtitle: Text(
                                op.ultimoError != null
                                    ? 'Error (${op.intentos} intentos): ${op.ultimoError}'
                                    : 'En espera de sincronización',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: op.ultimoError != null ? Colors.red.shade700 : Colors.grey.shade600,
                                ),
                              ),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.grey),
                                tooltip: 'Descartar de la cola',
                                onPressed: () => sync.removeOperation(op.id),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cerrar'),
            ),
            if (sync.queue.isNotEmpty)
              ElevatedButton.icon(
                onPressed: sync.isSyncing ? null : () => sync.syncNow(),
                icon: sync.isSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.sync_rounded, size: 16),
                label: Text(sync.isSyncing ? 'Sincronizando...' : 'Sincronizar Ahora'),
              ),
          ],
        );
      },
    );
  }
}
