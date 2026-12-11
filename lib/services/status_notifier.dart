import 'dart:async';

import 'package:flutter/foundation.dart';

import 'colab_service.dart';

/// Estado observable de la app (Colab). Solo expone estado: las
/// notificaciones del sistema las maneja otro módulo.
class StatusNotifier extends ChangeNotifier {
  static final StatusNotifier instance = StatusNotifier._();
  StatusNotifier._();

  /// Línea de Colab lista para mostrar: activo, sesiones o inactivo.
  String colab = 'Colab: inactivo';

  /// true si hay un ping corriendo sobre un endpoint.
  bool colabActivo = false;

  bool _inicializado = false;

  /// Inicializa el estado (idempotente): repinta una vez.
  void init() {
    if (_inicializado) return;
    _inicializado = true;
    refresh();
  }

  /// Relee el espejo del servicio y repinta. Nunca lanza.
  void refresh() {
    final cs = ColabService();
    unawaited(cs.refrescarEspejo());
    final activo = cs.pingActivo;
    final count = cs.activeSessionCount;
    final err = cs.espejoError.isNotEmpty ? ' · error: ${cs.espejoError}' : '';
    colabActivo = activo;
    colab = activo
        ? 'Colab: ACTIVO (${cs.activeEndpoint ?? ''} · '
            '${cs.espejoPings} pings$err)'
        : (count > 0 ? 'Colab: $count sesión(es)' : 'Colab: inactivo');
    notifyListeners();
  }
}
