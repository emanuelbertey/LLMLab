import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/colab_cli/prefabs/catalogo.dart';

void main() {
  test('catálogo de prefabs válido y con las plantillas propias', () {
    final ids = prefabsColab.map((p) => p.id).toSet();
    expect(ids.length, prefabsColab.length, reason: 'ids únicos');
    expect(prefabsColab.any((p) => p.id == 'hola-mundo'), isTrue);
    expect(prefabsColab.any((p) => p.id == 'lstm-char'), isTrue);

    for (final p in prefabsColab) {
      final f = File(p.asset);
      expect(f.existsSync(), isTrue, reason: 'falta ${p.asset}');
      expect(f.readAsStringSync().trim(), isNotEmpty, reason: p.asset);
      expect(p.asset.endsWith('.py'), isTrue, reason: p.asset);
    }
  });

  test('el prefab LSTM pide argumento y el hola mundo no', () {
    final lstm = prefabsColab.firstWhere((p) => p.id == 'lstm-char');
    final hola = prefabsColab.firstWhere((p) => p.id == 'hola-mundo');
    expect(lstm.pideArgumento, isTrue);
    expect(lstm.campos.length, 3);
    expect(hola.pideArgumento, isFalse);
  });
}
