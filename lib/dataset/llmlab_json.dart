/// LLM Lab format metadata, written next to the data.
///
/// - In a JSONL file: first line, `{"llmlab": {...}}`, one row per line.
/// - In a JSON file: first key of the object, `{"llmlab": {...}, ...rows}`,
///   so it is always at the beginning.
///
/// ```jsonl
/// {"llmlab": {"version": 1, "format": "messages", "origin": "chat"}}
/// {"messages": [{"role": "user", "content": "hola"}]}
/// ```
/// ```json
/// {"llmlab": {"version": 1, "format": "free", "origin": "datasets"},
///  "instruction": "...", "output": "..."}
/// ```
///
/// It is metadata, not a data row: it is separated when reading. JSON keys
/// are in English; UI texts stay in Spanish.
class LlmLabJson {
  /// Key that marks the metadata.
  static const key = 'llmlab';

  /// Format version (bumped if its meaning changes).
  static const currentVersion = 1;

  /// Row format. [messages] is a conversation (`messages` with
  /// `role`/`content`); [free] is any custom JSON.
  final String format;

  /// Fields each row carries (e.g. `['messages']`,
  /// `['instruction', 'input', 'output']`).
  final List<String> fields;

  /// Where the data came from: `chat`, `datasets`, `generation`,
  /// `translation`, `range`...
  final String origin;

  /// What produced it (model, template, source dataset...).
  final String generator;

  /// Extra fields from whoever created the data.
  final Map<String, Object?> extra;

  const LlmLabJson({
    this.format = 'free',
    this.fields = const [],
    this.origin = '',
    this.generator = '',
    this.extra = const {},
  });

  /// Reads the metadata from a JSON object, or `null` if it has none.
  static LlmLabJson? fromMap(Map<String, Object?> map) {
    final m = map[key];
    if (m is! Map) return null;
    final meta = m.cast<String, Object?>();
    return LlmLabJson(
      format: '${meta['format'] ?? 'free'}',
      fields: [
        for (final c in (meta['fields'] as List? ?? const [])) '$c',
      ],
      origin: '${meta['origin'] ?? ''}',
      generator: '${meta['generator'] ?? ''}',
      extra: {
        for (final e in meta.entries)
          if (e.key != 'format' &&
              e.key != 'fields' &&
              e.key != 'origin' &&
              e.key != 'generator' &&
              e.key != 'version')
            e.key: e.value,
      },
    );
  }

  /// The metadata block, ready to be written (`{"llmlab": {...}}`).
  Map<String, Object?> toJson() => {
        key: {
          'version': currentVersion,
          'format': format,
          'fields': fields,
          if (origin.isNotEmpty) 'origin': origin,
          if (generator.isNotEmpty) 'generator': generator,
          ...extra,
        },
      };

  /// Infers the metadata of a set of rows already in JSON: whether they
  /// are conversations and which fields each row has.
  static LlmLabJson fromRows(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return const LlmLabJson();
    final fields = rows.first.keys.toList();
    final isChat = rows.every((f) => f['messages'] is List);
    return LlmLabJson(format: isChat ? 'messages' : 'free', fields: fields);
  }

  LlmLabJson copyWith({
    String? format,
    List<String>? fields,
    String? origin,
    String? generator,
    Map<String, Object?>? extra,
  }) =>
      LlmLabJson(
        format: format ?? this.format,
        fields: fields ?? this.fields,
        origin: origin ?? this.origin,
        generator: generator ?? this.generator,
        extra: extra ?? this.extra,
      );

  /// One line for the UI.
  String get descripcion {
    final partes = <String>[
      'formato $format',
      'v$currentVersion',
      if (origin.isNotEmpty) 'origen $origin',
      if (generator.isNotEmpty) 'generador $generator',
      if (fields.isNotEmpty) 'campos ${fields.join(', ')}',
      for (final e in extra.entries) '${e.key} ${e.value}',
    ];
    return partes.join(' · ');
  }
}
