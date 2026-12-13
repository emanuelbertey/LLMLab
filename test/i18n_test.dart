import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/app/i18n.dart';

void main() {
  test('JSON de idiomas válidos y con las mismas claves', () {
    final es = I18n.aplanar(
        jsonDecode(File('assets/i18n/es.json').readAsStringSync()));
    final en = I18n.aplanar(
        jsonDecode(File('assets/i18n/en.json').readAsStringSync()));
    expect(es, isNotEmpty);
    expect(en.keys.toSet(), es.keys.toSet(),
        reason: 'es/en deben tener exactamente las mismas claves');
    for (final e in es.entries) {
      expect(e.value.trim(), isNotEmpty, reason: 'clave vacía: ${e.key}');
    }
  });

  test('fallback: idioma -> español -> clave, con interpolación', () {
    I18n.instance.inyectar('en', {'a.hola': 'Hello {nombre}'},
        {'a.hola': 'Hola {nombre}', 'a.solo_es': 'Solo español'});
    expect(t('a.hola', {'nombre': 'Emanuel'}), 'Hello Emanuel');
    expect(t('a.solo_es'), 'Solo español');
    expect(t('a.no_existe'), 'a.no_existe');
  });
}
