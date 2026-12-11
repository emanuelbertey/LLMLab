import 'dart:io';

import 'package:flutter/services.dart';

/// Puente al servicio nativo de Android (ping de Colab en segundo plano).
///
/// En escritorio (Windows/Linux) no hay servicio nativo: todos los métodos
/// son no-op. Nunca se llama un MethodChannel fuera de Android.
class Nativo {
  Nativo._();

  static const _canal = MethodChannel('lmmlab/nativo');

  /// true solo donde existe el servicio nativo (Android).
  static bool get _hayServicio => Platform.isAndroid;

  /// Frena el ping nativo (celda soltada desde la app).
  static Future<void> stopPing() async {
    if (!_hayServicio) return;
    try {
      await _canal.invokeMethod('stopPing');
    } catch (_) {}
  }
}
