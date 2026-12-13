import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/colab_cli/candado_pin.dart';
import 'package:lmmlab/colab_cli/cuaderno_json.dart';

void main() {
  group('CandadoPin (solo RAM)', () {
    test('no bloquea solo: arranca abierto', () {
      expect(CandadoPin.nuevo().bloqueado, isFalse);
    });

    test('activar bloquea y solo el mismo PIN desbloquea', () {
      final c = CandadoPin.nuevo();
      expect(c.activar('1234'), isTrue);
      expect(c.bloqueado, isTrue);
      expect(c.desbloquear('0000'), isFalse);
      expect(c.bloqueado, isTrue);
      expect(c.desbloquear('1234'), isTrue);
      expect(c.bloqueado, isFalse);
    });

    test('PIN vacío no activa y reactivar bloqueado no pisa el PIN', () {
      final c = CandadoPin.nuevo();
      expect(c.activar(''), isFalse);
      expect(c.bloqueado, isFalse);
      expect(c.activar('4321'), isTrue);
      expect(c.activar('9999'), isFalse);
      expect(c.desbloquear('9999'), isFalse);
      expect(c.desbloquear('4321'), isTrue);
    });
  });

  group('CuadernoJson', () {
    test('ida y vuelta conserva código, salida y estado', () {
      final texto = CuadernoJson.codificar(const [
        CeldaCuaderno(
            codigo: 'print("hola")', salida: 'hola', estado: 'ok'),
        CeldaCuaderno(codigo: 'x = 1'),
      ]);
      final celdas = CuadernoJson.decodificar(texto);
      expect(celdas.length, 2);
      expect(celdas[0].codigo, 'print("hola")');
      expect(celdas[0].salida, 'hola');
      expect(celdas[0].estado, 'ok');
      expect(celdas[1].codigo, 'x = 1');
      expect(celdas[1].salida, '');
    });

    test('rechaza archivos que no son cuaderno', () {
      expect(() => CuadernoJson.decodificar('no json'),
          throwsFormatException);
      expect(() => CuadernoJson.decodificar('{"a":1}'),
          throwsFormatException);
      expect(
          () => CuadernoJson.decodificar(
              '{"formato":"llmlab-cuaderno-colab","version":99,"celdas":[]}'),
          throwsFormatException);
    });
  });
}
