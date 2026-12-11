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
    if (ruta.toLowerCase().endsWith('.txt')) return leerTexto(ruta);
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

  /// Lee texto plano por bloques: marcas `--- título ---` seguidas
  /// del cuerpo. Sin marcas, cada párrafo separado por línea en blanco
  /// es una fila con sólo salida.
  static Future<List<FilaDataset>> leerTexto(String ruta) async {
    final f = File(ruta);
    if (!await f.exists()) return [];
    final contenido = await f.readAsString();
    final marca = RegExp(r'^---\s*(.*?)\s*---\s*$', multiLine: true);
    if (!marca.hasMatch(contenido)) {
      return contenido
          .split(RegExp(r'\n\s*\n'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .map((p) => FilaDataset(instruccion: '', salida: p))
          .toList();
    }
    final out = <FilaDataset>[];
    var titulo = '';
    var inicio = 0;
    for (final m in marca.allMatches(contenido)) {
      final cuerpo = contenido.substring(inicio, m.start).trim();
      if (cuerpo.isNotEmpty) {
        out.add(FilaDataset(instruccion: titulo, salida: cuerpo));
      }
      titulo = m.group(1)?.trim() ?? '';
      inicio = m.end;
    }
    final resto = contenido.substring(inicio).trim();
    if (resto.isNotEmpty) {
      out.add(FilaDataset(instruccion: titulo, salida: resto));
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
