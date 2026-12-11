import 'dart:convert';
import 'dart:io';

import 'modelo.dart';

/// Lectura/escritura JSONL con reanudación por conteo de líneas.
///
/// El checkpoint es el número de líneas ya escritas: si el proceso se
/// corta, se retoma desde ahí sin repetir.
class RepositorioDataset {
  RepositorioDataset._();

  static Future<List<FilaDataset>> leer(String ruta) async {
    final f = File(ruta);
    if (!await f.exists()) return [];
    final out = <FilaDataset>[];
    await for (final linea in f
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (linea.trim().isEmpty) continue;
      final m = jsonDecode(linea);
      if (m is Map<String, Object?>) {
        out.add(FilaDataset.fromJson(m));
      } else if (m is Map) {
        out.add(FilaDataset.fromJson(m.cast<String, Object?>()));
      }
    }
    return out;
  }

  /// Cuántas filas ya hay (checkpoint).
  static Future<int> contar(String ruta) async {
    final f = File(ruta);
    if (!await f.exists()) return 0;
    var n = 0;
    await for (final linea in f
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (linea.trim().isNotEmpty) n++;
    }
    return n;
  }

  /// Agrega filas al final (append + flush por lote).
  static Future<void> agregar(String ruta, Iterable<FilaDataset> filas) async {
    final f = File(ruta);
    await f.parent.create(recursive: true);
    final sink = f.openWrite(mode: FileMode.append);
    try {
      for (final fila in filas) {
        sink.writeln(jsonEncode(fila.toJson()));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  static Future<void> escribir(String ruta, Iterable<FilaDataset> filas) async {
    final f = File(ruta);
    await f.parent.create(recursive: true);
    final sink = f.openWrite(mode: FileMode.write);
    try {
      for (final fila in filas) {
        sink.writeln(jsonEncode(fila.toJson()));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }
}
