import 'dart:io';

import 'notificador_android.dart';
import 'notificador_desktop.dart';

/// Avisos del sistema: mismo contrato en Android, Windows y Linux.
///
/// - Android/Linux: flutter_local_notifications.
/// - Windows: local_notifier.
abstract class Notificador {
  Future<void> inicializar();

  Future<void> mostrar(String titulo, String cuerpo);

  /// Elige la implementación según la plataforma en la que corre.
  static Notificador crear() {
    if (Platform.isWindows) return NotificadorDesktop();
    if (Platform.isAndroid || Platform.isLinux) return NotificadorAndroid();
    return NotificadorNulo();
  }
}

/// Para iOS/macOS o tests: no hace nada.
class NotificadorNulo implements Notificador {
  @override
  Future<void> inicializar() async {}

  @override
  Future<void> mostrar(String titulo, String cuerpo) async {}
}
