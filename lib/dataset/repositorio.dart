import 'dart:convert';
import 'dart:io';

import 'llmlab_json.dart';
import 'modelo.dart';

/// JSONL/JSON read and write with resume by line count.
///
/// The checkpoint is the number of rows already written: if the process
/// is interrupted, it resumes from there without repeating.
///
/// Files carry `llmlab` metadata: the first line in JSONL, the first key
/// in JSON. When loading, the metadata is read if it is there; if not,
/// the file is read as plain JSONL or JSON depending on its shape.
class RepositorioDataset {
  RepositorioDataset._();

  /// Metadata of the last file read or written. Never null after a read:
  /// if the file had no `llmlab`, it is inferred from the rows.
  static LlmLabJson? ultimosMetadatos;

  /// True if the file is a single JSON document (object or array) rather
  /// than JSONL (one object per line).
  static bool _pareceJson(String contenido) {
    final t = contenido.trimLeft();
    if (!t.startsWith('{') && !t.startsWith('[')) return false;
    // A JSONL file has several lines that each are a JSON object.
    final lineas = t
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lineas.length <= 1) return true;
    // If every line parses alone, it is JSONL; otherwise a pretty JSON.
    for (final l in lineas) {
      try {
        jsonDecode(l);
      } catch (_) {
        return true;
      }
    }
    return false;
  }

  /// A JSON document -> rows. An array of objects is many rows; an
  /// object is one row (its `llmlab` key is separated if present).
  static List<FilaDataset> _filasDeJson(Object? doc) {
    final out = <FilaDataset>[];
    if (doc is List) {
      for (final e in doc) {
        if (e is Map) out.add(FilaDataset.fromJson(e.cast<String, Object?>()));
      }
      return out;
    }
    if (doc is Map) {
      final m = doc.cast<String, Object?>();
      final meta = LlmLabJson.fromMap(m);
      if (meta != null) ultimosMetadatos = meta;
      final datos = Map<String, Object?>.from(m)..remove(LlmLabJson.key);
      if (datos.isNotEmpty) out.add(FilaDataset.fromJson(datos));
    }
    return out;
  }

  static Future<List<FilaDataset>> leer(String ruta) async {
    ultimosMetadatos = null;
    if (ruta.toLowerCase().endsWith('.txt')) return leerTexto(ruta);
    final f = File(ruta);
    if (!await f.exists()) return [];
    final contenido = await f.readAsString();

    // Single JSON document: read as JSON (metadata is the first key).
    if (_pareceJson(contenido)) {
      final doc = jsonDecode(contenido);
      final out = _filasDeJson(doc);
      ultimosMetadatos ??= LlmLabJson.fromRows([for (final r in out) r.toJson()]);
      return out;
    }

    // JSONL: one object per line; the first can be the metadata.
    final out = <FilaDataset>[];
    for (final line in const LineSplitter().convert(contenido)) {
      if (line.trim().isEmpty) continue;
      Object? m;
      try {
        m = jsonDecode(line);
      } catch (_) {
        m = null;
      }
      if (m is Map) {
        final row = m.cast<String, Object?>();
        final meta = LlmLabJson.fromMap(row);
        if (meta != null) {
          ultimosMetadatos = meta;
        } else {
          out.add(FilaDataset.fromJson(row));
        }
      } else {
        // Not a JSON object: keep it as raw text so nothing is lost.
        out.add(FilaDataset(instruccion: '', salida: line));
      }
    }
    // Always know the format: if the file had no llmlab, infer it.
    ultimosMetadatos ??= LlmLabJson.fromRows([for (final r in out) r.toJson()]);
    return out;
  }

  /// Streams the rows of a file one by one (metadata separated), so big
  /// datasets are processed without loading everything in memory. JSONL is
  /// streamed line by line; `.json` and `.txt` fall back to [leer].
  static Stream<FilaDataset> flujo(String ruta) async* {
    final lower = ruta.toLowerCase();
    if (lower.endsWith('.json') || lower.endsWith('.txt')) {
      yield* Stream.fromIterable(await leer(ruta));
      return;
    }
    final f = File(ruta);
    if (!await f.exists()) return;
    await for (final line in f
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      Object? m;
      try {
        m = jsonDecode(line);
      } catch (_) {
        m = null;
      }
      if (m is Map) {
        final row = m.cast<String, Object?>();
        if (LlmLabJson.fromMap(row) != null) continue; // metadata line
        yield FilaDataset.fromJson(row);
      } else {
        yield FilaDataset(instruccion: '', salida: line);
      }
    }
  }

  /// Reads plain text in blocks: `--- title ---` markers followed by the
  /// body. Without markers, each blank-line separated paragraph is a row
  /// with output only.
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

  /// How many data rows are already there (checkpoint). The `llmlab`
  /// metadata is not counted.
  static Future<int> contar(String ruta) async {
    final f = File(ruta);
    if (!await f.exists()) return 0;
    var n = 0;
    await for (final line in f
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      try {
        final m = jsonDecode(line);
        if (m is Map && LlmLabJson.fromMap(m.cast<String, Object?>()) != null) {
          continue;
        }
      } catch (_) {}
      n++;
    }
    return n;
  }

  /// Appends rows at the end. If the file is new, the `llmlab` metadata
  /// goes first.
  static Future<void> agregar(
    String ruta,
    Iterable<FilaDataset> filas, {
    String origin = '',
    String generator = '',
  }) async {
    final f = File(ruta);
    await f.parent.create(recursive: true);
    final exists = await f.exists() && await f.length() > 0;
    final sink = f.openWrite(mode: FileMode.append);
    try {
      if (!exists) {
        final meta = LlmLabJson.fromRows([for (final fila in filas) fila.toJson()])
            .copyWith(origin: origin, generator: generator);
        sink.writeln(jsonEncode(meta.toJson()));
        ultimosMetadatos = meta;
      }
      for (final fila in filas) {
        sink.writeln(jsonEncode(fila.toJson()));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// Builds the full JSONL text (llmlab metadata + rows) for destinations
  /// that want bytes instead of a path (Android/SAF). Same content as
  /// [escribir]: a single format.
  static String textoJsonl(
    Iterable<FilaDataset> filas, {
    bool conMetadatos = true,
    String origin = '',
    String generator = '',
  }) {
    final lista = filas.toList();
    final b = StringBuffer();
    if (conMetadatos && lista.isNotEmpty) {
      final meta = LlmLabJson.fromRows([for (final fila in lista) fila.toJson()])
          .copyWith(origin: origin, generator: generator);
      b.writeln(jsonEncode(meta.toJson()));
    }
    for (final fila in lista) {
      b.writeln(jsonEncode(fila.toJson()));
    }
    return b.toString();
  }

  /// Writes the JSONL with the `llmlab` metadata line first (unless
  /// [conMetadatos] is false), so whoever reads it knows how to interpret
  /// the rows. The rest is one JSON row per line, verbatim.
  static Future<void> escribir(
    String ruta,
    Iterable<FilaDataset> filas, {
    bool conMetadatos = true,
    String origin = '',
    String generator = '',
  }) async {
    final f = File(ruta);
    await f.parent.create(recursive: true);
    final lista = filas.toList();
    final meta = LlmLabJson.fromRows([for (final fila in lista) fila.toJson()])
        .copyWith(origin: origin, generator: generator);
    final sink = f.openWrite(mode: FileMode.write);
    try {
      if (conMetadatos && lista.isNotEmpty) {
        sink.writeln(jsonEncode(meta.toJson()));
      }
      for (final fila in lista) {
        sink.writeln(jsonEncode(fila.toJson()));
      }
      await sink.flush();
      ultimosMetadatos = meta;
    } finally {
      await sink.close();
    }
  }

  /// Writes a single JSON document: `{"llmlab": {...}, ...campos}` with
  /// the metadata as the first key.
  static Future<void> escribirJson(
    String ruta,
    List<FilaDataset> filas, {
    bool conMetadatos = true,
    String origin = '',
    String generator = '',
  }) async {
    final f = File(ruta);
    await f.parent.create(recursive: true);
    final meta = LlmLabJson.fromRows([for (final fila in filas) fila.toJson()])
        .copyWith(origin: origin, generator: generator);
    final Object? doc = filas.length == 1
        ? {
            if (conMetadatos) ...meta.toJson(),
            ...filas.single.toJson(),
          }
        : {
            if (conMetadatos) ...meta.toJson(),
            'rows': [for (final fila in filas) fila.toJson()],
          };
    await f.writeAsString(jsonEncode(doc));
    ultimosMetadatos = meta;
  }
}
