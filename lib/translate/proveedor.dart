/// Configuración de un proveedor compatible con OpenAI
/// (OpenRouter free, Groq, Ollama, opencode, etc.).
class ConfigProveedor {
  final String baseUrl;
  final String apiKey;
  final String modelo;
  final Duration timeout;

  const ConfigProveedor({
    required this.baseUrl,
    required this.apiKey,
    required this.modelo,
    this.timeout = const Duration(seconds: 120),
  });

  bool get valido =>
      baseUrl.trim().isNotEmpty &&
      modelo.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty;

  ConfigProveedor copyWith({
    String? baseUrl,
    String? apiKey,
    String? modelo,
    Duration? timeout,
  }) =>
      ConfigProveedor(
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        modelo: modelo ?? this.modelo,
        timeout: timeout ?? this.timeout,
      );
}

/// Proveedor de chat: una sola operación, completar un prompt.
abstract class ProveedorChat {
  Future<String> completar(String prompt, {double temperatura = 0.2});

  void cerrar();
}
