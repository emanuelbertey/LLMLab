import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notificador.dart';

/// Notificaciones en Android (y Linux, que también soporta el plugin).
class NotificadorAndroid implements Notificador {
  final _plugin = FlutterLocalNotificationsPlugin();
  var _listo = false;
  var _id = 0;

  @override
  Future<void> inicializar() async {
    if (_listo) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const linux = LinuxInitializationSettings(defaultActionName: 'Abrir');
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, linux: linux),
    );
    if (Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }
    _listo = true;
  }

  @override
  Future<void> mostrar(String titulo, String cuerpo) async {
    await inicializar();
    const detalles = NotificationDetails(
      android: AndroidNotificationDetails(
        'lmmlab',
        'lmmlab',
        channelDescription: 'Descargas, traducciones y tareas Colab',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      linux: LinuxNotificationDetails(),
    );
    await _plugin.show(
      id: _id++,
      title: titulo,
      body: cuerpo,
      notificationDetails: detalles,
    );
  }
}
