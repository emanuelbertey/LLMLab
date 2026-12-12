/// One dataset row in a common shape (Alpaca/Dolly -> one format).
///
/// It also represents chat conversations: the messages
/// (`[{"role": ..., "content": ...}]`) live in [extra] and are kept
/// verbatim when reading and rewriting the JSONL.
class FilaDataset {
  final String instruccion;
  final String entrada;
  final String salida;
  final String? idioma;

  /// Fields that are not the standard ones (kept when rewriting).
  final Map<String, Object?> extra;

  const FilaDataset({
    required this.instruccion,
    this.entrada = '',
    required this.salida,
    this.idioma,
    this.extra = const {},
  });

  /// Accepts Alpaca (instruction/input/output) and Dolly
  /// (instruction/context/response), in English or Spanish.
  factory FilaDataset.fromJson(Map<String, Object?> m) {
    final extra = <String, Object?>{...m};
    String take(List<String> keys) {
      for (final c in keys) {
        final v = extra.remove(c);
        if (v != null) return '$v';
      }
      return '';
    }

    return FilaDataset(
      instruccion: take(const ['instruction', 'instruccion']),
      entrada: take(const ['input', 'context', 'entrada']),
      salida: take(const ['output', 'response', 'salida']),
      idioma: extra.remove('idioma') as String?,
      extra: extra,
    );
  }

  /// Chat messages (`[{"role": ..., "content": ...}]`) stored in
  /// [extra]. Empty when the row is not a conversation.
  List<Map<String, Object?>> get messages {
    final m = extra['messages'];
    if (m is! List) return const [];
    return [
      for (final e in m)
        if (e is Map) e.cast<String, Object?>(),
    ];
  }

  bool get isChat => messages.isNotEmpty;

  /// Message contents, for contamination/language filters.
  String get _messagesText => messages
      .map((m) => '${m['content'] ?? ''}')
      .where((t) => t.trim().isNotEmpty)
      .join('\n');

  /// First content of a role (useful for chat previews).
  String messageFrom(String role) {
    for (final m in messages) {
      if (m['role'] == role) return '${m['content'] ?? ''}';
    }
    return '';
  }

  /// Rewrites the row keeping its original shape: empty standard fields
  /// are not invented, and extra fields (whatever you define in your
  /// flow, `messages`, etc.) go verbatim. A saved row reopens identical.
  Map<String, Object?> toJson() => {
        if (instruccion.isNotEmpty) 'instruction': instruccion,
        if (entrada.isNotEmpty) 'input': entrada,
        if (salida.isNotEmpty) 'output': salida,
        if (idioma != null) 'idioma': idioma,
        ...extra,
      };

  /// Full text for contamination / language filters.
  String get texto => [
        instruccion,
        entrada,
        if (isChat) _messagesText,
        salida,
      ].where((t) => t.trim().isNotEmpty).join('\n');

  bool get vacia => texto.trim().isEmpty;

  FilaDataset conIdioma(String valor) => FilaDataset(
        instruccion: instruccion,
        entrada: entrada,
        salida: salida,
        idioma: valor,
        extra: extra,
      );
}
