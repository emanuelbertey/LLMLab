import 'dart:convert';

import 'modelo.dart';

/// Parseo entrada → flujo en JSON, definido por el usuario:
/// - Entrada: un objeto JSON de variables (`{"premisa": ..., ...}`).
/// - Flujo: un objeto JSON plantilla por fila, con `{variable}` en los
///   textos (ej. instruction/input/output). Al expandir y parsear sale
///   la fila del dataset; los campos extra del flujo se conservan.
class ParseoFlujo {
  ParseoFlujo._();

  /// Parsea la entrada: debe ser un objeto JSON (no lista ni texto suelto).
  static Map<String, Object?> parsearEntrada(String texto) {
    final m = jsonDecode(texto);
    if (m is! Map) {
      throw const FormatException('la entrada debe ser un objeto JSON');
    }
    return m.cast<String, Object?>();
  }

  /// Reemplaza `{clave}` por el valor de cada variable.
  static String expandir(String tpl, Map<String, Object?> vars) {
    var t = tpl;
    for (final e in vars.entries) {
      t = t.replaceAll('{${e.key}}', '${e.value}');
    }
    return t;
  }

  /// Una fila: expande el flujo con [vars], lo parsea como JSON y lo
  /// pasa al formato común. Si [salida] viene (modo modelo), pisa el
  /// `output` del flujo con el texto del modelo.
  static FilaDataset desdeFlujo(
      Map<String, Object?> vars, String flujoJson,
      {String? salida}) {
    final expandido = expandir(flujoJson, vars);
    final m = jsonDecode(expandido);
    if (m is! Map) {
      throw const FormatException('el flujo expandido no es un objeto JSON');
    }
    final mapa = m.cast<String, Object?>();
    if (salida != null) {
      mapa['output'] = salida;
      // Cadena de diálogo: el texto del modelo va al último mensaje
      // del asistente, si el flujo trae `messages`.
      final mensajes = mapa['messages'];
      if (mensajes is List) {
        for (var i = mensajes.length - 1; i >= 0; i--) {
          final msg = mensajes[i];
          if (msg is Map && msg['role'] == 'assistant') {
            msg['content'] = salida;
            break;
          }
        }
      }
    }
    return FilaDataset.fromJson(mapa);
  }
}
