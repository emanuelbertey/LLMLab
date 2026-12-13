import 'package:flutter/material.dart';

import '../../services/colab_service.dart';
import '../i18n.dart';

/// Ventana con el detalle de pings de Colab. La pestaña y el diálogo
/// solo muestran el contador acumulado; el log completo vive acá y
/// no llena ninguna pantalla.
Future<void> showColabPingLog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: ColabService(),
      builder: (ctx, _) {
        final svc = ColabService();
        final log = svc.pingLog.reversed.toList();
        return AlertDialog(
          title: Text(t('colab.log_pings_titulo')),
          content: SizedBox(
            width: 520,
            height: 380,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('colab.pings_acumulados', {'n': svc.pingsTotales}) +
                      (svc.ultimoPingHora != null
                          ? t('colab.ultimo_ping', {'hora': svc.ultimoPingHora})
                          : '') +
                      (svc.activeEndpoint != null
                          ? t('colab.sesion_actual',
                              {'sesion': svc.activeEndpoint})
                          : ''),
                  style: const TextStyle(fontSize: 13),
                ),
                if (svc.espejoDart.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(svc.espejoDart,
                        style: const TextStyle(fontSize: 12)),
                  ),
                if (svc.espejoError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(svc.espejoError,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.redAccent)),
                  ),
                const Divider(height: 20),
                Expanded(
                  child: log.isEmpty
                      ? Text(t('colab.sin_pings'),
                          style: const TextStyle(fontSize: 13))
                      : ListView.builder(
                          itemCount: log.length,
                          itemBuilder: (_, i) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: SelectableText(log[i],
                                style: const TextStyle(
                                    fontFamily: 'monospace', fontSize: 12)),
                          ),
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('comun.cerrar')),
            ),
          ],
        );
      },
    ),
  );
}
