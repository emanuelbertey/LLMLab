import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../services/settings.dart';

/// Traductor de GUI por JSON: cada botón y diálogo lee su texto de
/// `assets/i18n/<idioma>.json` con claves por sección
/// (`generar.generar_ahora`, `comun.guardar`, ...).
///
/// Cambiar el JSON cambia el idioma sin tocar código. Fallback:
/// idioma elegido -> español -> la clave misma (así se ve qué falta).
/// Interpolación: `t('generar.filas', {'n': 5})` reemplaza `{n}`.
class I18n extends ChangeNotifier {
  static final I18n instance = I18n._();
  I18n._();

  static const idiomas = ['es', 'en'];

  String idioma = 'es';
  Map<String, String> _actual = const {};
  Map<String, String> _respaldo = const {};

  bool get cargado => _actual.isNotEmpty;

  /// Carga el idioma guardado en Settings (default español).
  Future<void> cargar() => _cargar(Settings.instance.idioma);

  Future<void> _cargar(String nuevo) async {
    idioma = idiomas.contains(nuevo) ? nuevo : 'es';
    _respaldo = await _leer('es');
    _actual = idioma == 'es' ? _respaldo : await _leer(idioma);
    notifyListeners();
  }

  Future<Map<String, String>> _leer(String codigo) async {
    try {
      final txt = await rootBundle.loadString('assets/i18n/$codigo.json');
      return aplanar(jsonDecode(txt));
    } catch (_) {
      return const {};
    }
  }

  /// Aplana `{"generar": {"generar_ahora": "..."}}` a
  /// `{"generar.generar_ahora": "..."}`. También acepta claves planas.
  static Map<String, String> aplanar(Object? json) {
    final out = <String, String>{};
    void bajar(String prefijo, Object? valor) {
      if (valor is Map) {
        valor.forEach((k, v) =>
            bajar(prefijo.isEmpty ? '$k' : '$prefijo.$k', v));
      } else if (valor != null) {
        out[prefijo] = '$valor';
      }
    }

    bajar('', json);
    return out;
  }

  /// Solo para tests: inyecta mapas sin assets.
  @visibleForTesting
  void inyectar(String codigo, Map<String, String> actual,
      Map<String, String> respaldo) {
    idioma = codigo;
    _actual = actual;
    _respaldo = respaldo;
    notifyListeners();
  }

  String traducir(String clave, [Map<String, Object?> params = const {}]) {
    var texto = _actual[clave] ?? _respaldo[clave] ?? clave;
    params.forEach((k, v) => texto = texto.replaceAll('{$k}', '$v'));
    return texto;
  }

  /// Cambia el idioma en caliente y lo persiste.
  Future<void> setIdioma(String nuevo) async {
    if (nuevo == idioma && cargado) return;
    Settings.instance.idioma = nuevo;
    await _cargar(nuevo);
    await Settings.instance.save();
  }
}

/// Atajo global: `t('comun.guardar')`.
String t(String clave, [Map<String, Object?> params = const {}]) =>
    I18n.instance.traducir(clave, params);
