import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/ejemplos/catalogo.dart';

void main() {
  test('el catálogo de ejemplos apunta a archivos válidos', () {
    final ids = ejemplosKernel.map((e) => e.id).toSet();
    expect(ids.length, ejemplosKernel.length, reason: 'ids únicos');

    for (final e in ejemplosKernel) {
      final f = File(e.asset);
      expect(f.existsSync(), isTrue, reason: 'falta ${e.asset}');
      expect(f.readAsStringSync().trim(), isNotEmpty, reason: e.asset);
      if (e.notebook) {
        final m = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
        expect(m['nbformat'], 4, reason: '${e.asset} debe ser nbformat 4');
        expect(m['cells'], isA<List>(), reason: '${e.asset} sin cells');
      }
      expect(e.plataformas, isNotEmpty);
    }
  });
}
