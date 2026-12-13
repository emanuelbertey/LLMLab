import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'proveedor.dart';

/// Proveedor compatible con la API de OpenAI (`/chat/completions`).
///
/// Reintenta con backoff ante 429/5xx y errores de red, igual que el
/// script de referencia en Python.
class ProveedorOpenAI implements ProveedorChat {
  final ConfigProveedor config;
  final http.Client _client;
  final int reintentos;

  ProveedorOpenAI(this.config, {http.Client? client, this.reintentos = 5})
      : _client = client ?? http.Client();

  @override
  Future<String> completar(String prompt, {double temperatura = 0.2}) =>
      conversar([
        {'role': 'user', 'content': prompt}
      ], temperatura: temperatura);

  @override
  Future<String> conversar(List<Map<String, Object?>> mensajes,
      {double temperatura = 0.8}) async {
    if (!config.valido) {
      throw StateError('Faltan baseUrl, modelo o apiKey del proveedor');
    }
    String armarCuerpo({required bool conTemperatura}) => jsonEncode({
          'model': config.modelo,
          'messages': mensajes,
          if (conTemperatura) 'temperature': temperatura,
        });
    var cuerpo = armarCuerpo(conTemperatura: true);
    // Algunos proveedores (savant/subq) solo aceptan temperature=1:
    // ante ese 400 se reintenta una vez sin temperature, solo.
    var reintentadoSinTemperatura = false;
    final uri = Uri.parse('${config.baseUrl.replaceAll(RegExp(r'/+$'), '')}'
        '/chat/completions');

    var espera = const Duration(seconds: 5);
    Object? ultimo;
    for (var intento = 0; intento < reintentos; intento++) {
      try {
        final r = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${config.apiKey}',
              },
              body: cuerpo,
            )
            .timeout(config.timeout);
        if (r.statusCode == 429 || r.statusCode >= 500) {
          ultimo = 'HTTP ${r.statusCode}';
        } else if (r.statusCode == 400 &&
            !reintentadoSinTemperatura &&
            r.body.toLowerCase().contains('temperature')) {
          reintentadoSinTemperatura = true;
          cuerpo = armarCuerpo(conTemperatura: false);
          intento--;
          continue;
        } else if (r.statusCode >= 400) {
          throw StateError('HTTP ${r.statusCode}: ${r.body}');
        } else {
          final m = jsonDecode(r.body) as Map<String, Object?>;
          final choices = m['choices'] as List?;
          final msg = (choices?.first as Map?)?['message'] as Map?;
          return '${msg?['content'] ?? ''}';
        }
      } on TimeoutException catch (e) {
        ultimo = e;
      } on http.ClientException catch (e) {
        ultimo = e;
      }
      if (intento < reintentos - 1) {
        await Future<void>.delayed(espera);
        espera *= 2;
      }
    }
    throw StateError('El proveedor falló tras $reintentos intentos: $ultimo');
  }

  @override
  void cerrar() => _client.close();
}
