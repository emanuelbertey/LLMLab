import 'package:local_notifier/local_notifier.dart';

import 'notificador.dart';

/// Notificaciones nativas en escritorio (Windows; Linux usa el otro).
class NotificadorDesktop implements Notificador {
  var _listo = false;
  var _id = 0;

  @override
  Future<void> inicializar() async {
    if (_listo) return;
    await localNotifier.setup(appName: 'lmmlab');
    _listo = true;
  }

  @override
  Future<void> mostrar(String titulo, String cuerpo) async {
    await inicializar();
    final n = LocalNotification(
      identifier: 'lmmlab_${_id++}',
      title: titulo,
      body: cuerpo,
    );
    await n.show();
  }
}
