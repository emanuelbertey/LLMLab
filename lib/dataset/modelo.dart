/// Fila de dataset con un formato común (Alpaca/Dolly → uno solo).
class FilaDataset {
  final String instruccion;
  final String entrada;
  final String salida;
  final String? idioma;

  /// Campos que no son los estándar (se conservan al reescribir).
  final Map<String, Object?> extra;

  const FilaDataset({
    required this.instruccion,
    this.entrada = '',
    required this.salida,
    this.idioma,
    this.extra = const {},
  });

  /// Acepta Alpaca (instruction/input/output) y Dolly
  /// (instruction/context/response), ya en inglés o español.
  factory FilaDataset.fromJson(Map<String, Object?> m) {
    final extra = <String, Object?>{...m};
    String sacar(List<String> claves) {
      for (final c in claves) {
        final v = extra.remove(c);
        if (v != null) return '$v';
      }
      return '';
    }

    return FilaDataset(
      instruccion: sacar(const ['instruction', 'instruccion']),
      entrada: sacar(const ['input', 'context', 'entrada']),
      salida: sacar(const ['output', 'response', 'salida']),
      idioma: extra.remove('idioma') as String?,
      extra: extra,
    );
  }

  Map<String, Object?> toJson() => {
        'instruction': instruccion,
        if (entrada.isNotEmpty) 'input': entrada,
        'output': salida,
        if (idioma != null) 'idioma': idioma,
        ...extra,
      };

  /// Texto completo para filtros de contaminación / idioma.
  String get texto => [instruccion, entrada, salida]
      .where((t) => t.trim().isNotEmpty)
      .join('\n');

  bool get vacia => texto.trim().isEmpty;

  FilaDataset conIdioma(String valor) => FilaDataset(
        instruccion: instruccion,
        entrada: entrada,
        salida: salida,
        idioma: valor,
        extra: extra,
      );
}
