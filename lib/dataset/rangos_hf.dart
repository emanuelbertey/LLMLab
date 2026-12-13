import 'dart:convert';

import 'package:http/http.dart' as http;

import 'modelo.dart';

/// Resultado de pedir un bloque por rango.
class ResultadoRango {
  final List<FilaDataset> filas;
  final int bytes;
  final int bytesSaltados;
  final bool agotado;

  const ResultadoRango({
    required this.filas,
    required this.bytes,
    required this.bytesSaltados,
    required this.agotado,
  });
}

/// Filas y tamaño reales de un dataset/config/split (datasets-server
/// `/size`), para las tarjetas de la guía sin inventar conteos.
class TamanoDataset {
  final int filas;
  final int bytes;
  const TamanoDataset({required this.filas, required this.bytes});

  /// Elige la entrada del split pedido; si no está, la del config y
  /// si no, la del dataset entero. Null si la respuesta no trae filas.
  static TamanoDataset? desdeJson(Map<String, Object?> m,
      {String? config, String split = 'train'}) {
    final size = m['size'];
    if (size is! Map) return null;
    TamanoDataset? de(Object? e) {
      if (e is! Map) return null;
      final filas = e['num_rows'];
      final bytes =
          e['num_bytes_parquet_files'] ?? e['num_bytes_original_files'];
      if (filas is! num || bytes is! num) return null;
      return TamanoDataset(filas: filas.toInt(), bytes: bytes.toInt());
    }

    final splits = size['splits'];
    if (splits is List) {
      for (final e in splits) {
        if (e is Map &&
            e['split'] == split &&
            (config == null ||
                config.trim().isEmpty ||
                e['config'] == config.trim())) {
          final t = de(e);
          if (t != null) return t;
        }
      }
    }
    return de(size['config']) ??
        de(size['dataset']) ??
        (size['configs'] is List && (size['configs'] as List).isNotEmpty
            ? de((size['configs'] as List).first)
            : null);
  }

  /// 1841155 -> "1.841.155" (separador de miles es).
  static String formatearFilas(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return b.toString();
  }

  /// Bytes -> "3,5 GB" / "98,2 MB" / "512 KB".
  static String formatearBytes(int bytes) {
    String v(double x, String u) =>
        '${x.toStringAsFixed(x >= 100 ? 0 : 1).replaceAll('.', ',')} $u';
    if (bytes >= 1000000000) return v(bytes / 1000000000, 'GB');
    if (bytes >= 1000000) return v(bytes / 1000000, 'MB');
    if (bytes >= 1000) return v(bytes / 1000, 'KB');
    return '$bytes B';
  }
}

/// Trae un bloque por rango de bytes desde Hugging Face: el bloque N
/// es la ventana absoluta `[N*MB, (N+1)*MB)` del stream del dataset,
/// contada sobre el texto formateado de cada fila. No baja el dataset
/// entero: pide páginas de filas al datasets-server y descarta las de
/// los bloques anteriores.
///
/// Para filas con `title`/`text` (Wikipedia) el texto contado es
/// `--- titulo ---\ntexto\n\n`.
class ServicioRangosHf {
  final http.Client _client;
  final bool _propio;

  ServicioRangosHf({http.Client? client})
      : _client = client ?? http.Client(),
        _propio = client == null;

  void cerrar() {
    if (_propio) _client.close();
  }

  /// Texto con el que se cuentan los bytes de una fila.
  static String textoDeFila(Map<String, Object?> fila) {
    final titulo = fila['title'];
    final texto = fila['text'];
    if (titulo != null && texto != null) return '--- $titulo ---\n$texto\n\n';
    final t =
        fila['text'] ?? fila['output'] ?? fila['response'] ?? fila['salida'];
    if (t != null) return '$t\n\n';
    return jsonEncode(fila);
  }

  static int bytesDeFila(Map<String, Object?> fila) =>
      utf8.encode(textoDeFila(fila)).length;

  /// Fila del servidor al formato común. Si trae `text` y el parseo
  /// Alpaca/Dolly quedó sin salida, usa el título como instrucción y
  /// el texto como salida.
  static FilaDataset filaDe(Map<String, Object?> fila) {
    final porJson = FilaDataset.fromJson(Map<String, Object?>.from(fila));
    final texto = fila['text'];
    if (porJson.salida.isNotEmpty || texto == null) return porJson;
    final extra = Map<String, Object?>.from(fila)
      ..remove('title')
      ..remove('text');
    return FilaDataset(
      instruccion: '${fila['title'] ?? ''}',
      salida: '$texto',
      extra: extra,
    );
  }

  /// Una página de filas crudas del datasets-server (`/rows`).
  Future<List<Map<String, Object?>>> _pagina({
    required String dataset,
    String? config,
    required String split,
    required int offset,
    required int length,
    String? token,
  }) async {
    final params = <String, String>{
      'dataset': dataset.trim(),
      'split': split.trim().isEmpty ? 'train' : split.trim(),
      'offset': '$offset',
      'length': '$length',
    };
    if (config != null && config.trim().isNotEmpty) {
      params['config'] = config.trim();
    }
    final uri = Uri.https('datasets-server.huggingface.co', '/rows', params);
    final r = await _client.get(uri, headers: {
      if (token != null && token.trim().isNotEmpty)
        'Authorization': 'Bearer ${token.trim()}',
    }).timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) {
      final cuerpo = r.body.length > 300 ? r.body.substring(0, 300) : r.body;
      throw StateError('datasets-server HTTP ${r.statusCode}: $cuerpo');
    }
    final m = jsonDecode(r.body) as Map<String, Object?>;
    final rows = (m['rows'] as List?) ?? const [];
    return [
      for (final item in rows)
        ((item as Map)['row'] as Map).cast<String, Object?>(),
    ];
  }

  /// Filas/tamaño reales del split vía `/size`. Null si el servidor
  /// todavía no los tiene (pending/failed) — la UI muestra "—".
  Future<TamanoDataset?> traerTamano({
    required String dataset,
    String? config,
    String split = 'train',
    String? token,
  }) async {
    final params = <String, String>{'dataset': dataset.trim()};
    if (config != null && config.trim().isNotEmpty) {
      params['config'] = config.trim();
    }
    final uri = Uri.https('datasets-server.huggingface.co', '/size', params);
    final r = await _client.get(uri, headers: {
      if (token != null && token.trim().isNotEmpty)
        'Authorization': 'Bearer ${token.trim()}',
    }).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) {
      throw StateError('datasets-server /size HTTP ${r.statusCode}');
    }
    return TamanoDataset.desdeJson(
        (jsonDecode(r.body) as Map).cast<String, Object?>(),
        config: config,
        split: split);
  }

  /// Trae las filas `[desde, hasta)` del split, paginando de a 100
  /// (máximo del datasets-server). `agotado` si el dataset se terminó
  /// antes de llegar a `hasta`.
  Future<ResultadoRango> traerFilas({
    required String dataset,
    String? config,
    String split = 'train',
    required int desde,
    required int hasta,
    String? token,
    void Function(int filas, int bytes, int saltados)? progreso,
  }) async {
    if (dataset.trim().isEmpty) {
      throw ArgumentError('dataset vacío');
    }
    if (desde < 0) throw ArgumentError('desde debe ser >= 0');
    if (hasta <= desde) throw ArgumentError('hasta debe ser > desde');
    final filas = <FilaDataset>[];
    var bytes = 0;
    var offset = desde;
    while (offset < hasta) {
      final length = (hasta - offset).clamp(1, 100);
      final rows = await _pagina(
        dataset: dataset,
        config: config,
        split: split,
        offset: offset,
        length: length,
        token: token,
      );
      if (rows.isEmpty) {
        return ResultadoRango(
            filas: filas, bytes: bytes, bytesSaltados: 0, agotado: true);
      }
      for (final row in rows) {
        bytes += bytesDeFila(row);
        filas.add(filaDe(row));
      }
      offset += rows.length;
      progreso?.call(filas.length, bytes, 0);
      if (rows.length < length) {
        return ResultadoRango(
            filas: filas, bytes: bytes, bytesSaltados: 0, agotado: true);
      }
    }
    return ResultadoRango(
        filas: filas, bytes: bytes, bytesSaltados: 0, agotado: false);
  }

  Future<ResultadoRango> traerBloque({
    required String dataset,
    String? config,
    String split = 'train',
    required int bloque,
    double bloqueMb = 3.0,
    String? token,
    void Function(int filas, int bytes, int saltados)? progreso,
  }) async {
    if (dataset.trim().isEmpty) {
      throw ArgumentError('dataset vacío');
    }
    if (bloque < 0) throw ArgumentError('bloque debe ser >= 0');
    if (!(bloqueMb > 0)) throw ArgumentError('bloqueMb debe ser > 0');

    final objetivo = (bloqueMb * 1024 * 1024).round();
    final aSaltar = bloque * objetivo;
    final filas = <FilaDataset>[];
    var offset = 0;
    var saltados = 0;
    var bytes = 0;

    while (true) {
      final rows = await _pagina(
        dataset: dataset,
        config: config,
        split: split,
        offset: offset,
        length: 100,
        token: token,
      );
      if (rows.isEmpty) {
        return ResultadoRango(
            filas: filas, bytes: bytes, bytesSaltados: saltados, agotado: true);
      }
      for (final row in rows) {
        final tam = bytesDeFila(row);
        if (saltados < aSaltar) {
          saltados += tam;
          progreso?.call(filas.length, bytes, saltados);
          continue;
        }
        // Artículo más grande que el bloque: se saltea.
        if (tam > objetivo) {
          progreso?.call(filas.length, bytes, saltados);
          continue;
        }
        if (bytes + tam > objetivo) {
          return ResultadoRango(
              filas: filas,
              bytes: bytes,
              bytesSaltados: saltados,
              agotado: false);
        }
        filas.add(filaDe(row));
        bytes += tam;
        progreso?.call(filas.length, bytes, saltados);
      }
      offset += rows.length;
      if (rows.length < 100) {
        return ResultadoRango(
            filas: filas, bytes: bytes, bytesSaltados: saltados, agotado: true);
      }
    }
  }
}
