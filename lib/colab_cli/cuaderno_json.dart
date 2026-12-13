import 'dart:convert';

/// Cuaderno de celdas Colab Python en JSON versionado, para guardar
/// todas las celdas en un archivo y recuperarlas abriéndolo.
///
/// Formato v1:
/// {
///   "formato": "llmlab-cuaderno-colab",
///   "version": 1,
///   "celdas": [{"codigo": "...", "salida": "...", "estado": "ok"}]
/// }
class CeldaCuaderno {
  final String codigo;
  final String salida;
  final String estado;

  const CeldaCuaderno({
    required this.codigo,
    this.salida = '',
    this.estado = '',
  });

  Map<String, Object?> toJson() => {
        'codigo': codigo,
        if (salida.isNotEmpty) 'salida': salida,
        if (estado.isNotEmpty) 'estado': estado,
      };

  factory CeldaCuaderno.fromJson(Map<String, Object?> m) => CeldaCuaderno(
        codigo: '${m['codigo'] ?? m['code'] ?? ''}',
        salida: '${m['salida'] ?? m['output'] ?? ''}',
        estado: '${m['estado'] ?? m['status'] ?? ''}',
      );
}

abstract final class CuadernoJson {
  static const formato = 'llmlab-cuaderno-colab';
  static const version = 1;

  static String codificar(List<CeldaCuaderno> celdas) =>
      const JsonEncoder.withIndent('  ').convert({
        'formato': formato,
        'version': version,
        'celdas': [for (final c in celdas) c.toJson()],
      });

  /// Decodifica un cuaderno. Lanza [FormatException] si no es un
  /// cuaderno válido (nunca devuelve una lista a medias en silencio).
  static List<CeldaCuaderno> decodificar(String texto) {
    final Object? d;
    try {
      d = jsonDecode(texto);
    } catch (_) {
      throw const FormatException('El archivo no es JSON válido');
    }
    if (d is! Map) {
      throw const FormatException('El archivo no es un cuaderno JSON');
    }
    final m = d.cast<String, Object?>();
    if (m['formato'] != formato) {
      throw const FormatException(
          'El archivo no es un cuaderno de LLMLab (formato distinto)');
    }
    final v = (m['version'] as num?)?.toInt() ?? 0;
    if (v < 1 || v > version) {
      throw FormatException('Versión de cuaderno no soportada: $v');
    }
    final lista = m['celdas'];
    if (lista is! List) {
      throw const FormatException('El cuaderno no trae la lista de celdas');
    }
    return [
      for (final e in lista)
        if (e is Map)
          CeldaCuaderno.fromJson(e.cast<String, Object?>())
        else
          throw const FormatException('Una celda del cuaderno está mal'),
    ];
  }
}
