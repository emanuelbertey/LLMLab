import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lmmlab/translate/proveedor.dart';
import 'package:lmmlab/translate/proveedor_openai.dart';

void main() {
  test('400 por temperature: reintenta sin temperature y responde',
      () async {
    final cuerpos = <Map<String, Object?>>[];
    final cliente = MockClient((req) async {
      cuerpos.add(jsonDecode(req.body) as Map<String, Object?>);
      if (cuerpos.length == 1) {
        return http.Response(
          jsonEncode({
            'error': {
              'message': "Unsupported value: 'temperature' must be 1."
            }
          }),
          400,
        );
      }
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'content': 'ok'}
            }
          ]
        }),
        200,
      );
    });
    final p = ProveedorOpenAI(
      const ConfigProveedor(
        baseUrl: 'https://ejemplo.invalid/v1',
        apiKey: 'clave-de-prueba',
        modelo: 'subq-savant-1.4',
      ),
      client: cliente,
    );
    final texto = await p.conversar([
      {'role': 'user', 'content': 'hola'}
    ]);
    expect(texto, 'ok');
    expect(cuerpos.length, 2);
    expect(cuerpos.first.containsKey('temperature'), isTrue);
    expect(cuerpos.last.containsKey('temperature'), isFalse);
    p.cerrar();
  });
}
