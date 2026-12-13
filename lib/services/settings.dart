import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'app_db.dart';
import 'clave_sesion.dart';
import 'crypto_vault.dart';

/// Config persistente de la app en `settings.json` (appSupport).
///
/// Acá va SOLO config simple: tema y ruta del SQL de cuenta. Nada de
/// pass ni credenciales. Las llaves OAuth de Colab se guardan en `app.db`
/// cifradas con [CryptoVault] y la pass de la sesión ([masterKey]).
///
/// Es un [ChangeNotifier]: la app escucha para cambiar el tema en vivo.
class Settings extends ChangeNotifier {
  static final Settings instance = Settings._();
  Settings._();

  /// Llaves OAuth de Colab puestas a mano por el usuario (vacío = usar
  /// las embebidas en ColabConfig). En memoria: en disco van cifradas.
  String colabClientId = '';
  String colabClientSecret = '';

  /// Tema: 'claro', 'oscuro' o 'sistema'.
  String tema = 'oscuro';

  /// Idioma de la GUI: 'es' o 'en' (assets/i18n/<idioma>.json).
  String idioma = 'es';

  /// SQL de cuenta alterno (vacío = el `app.db` de appSupport). La ruta
  /// real se aplica en `AppDb.rutaAlterna`.
  String sqlCuentaRuta = '';

  /// Pass de la sesión (la que se pide al iniciar). Nunca se persiste.
  String get masterKey => ClaveSesion.clave;

  bool _loaded = false;

  /// El load en curso: los save() lo ESPERAN para no pisar lo bueno con
  /// los defaults en memoria.
  Future<void>? _cargando;

  /// Cola de guardados: los save() corren de a uno.
  static Future<void> _cola = Future.value();

  Future<void> load() async {
    if (_loaded) return;
    _cargando ??= _cargar();
    try {
      await _cargando;
    } finally {
      _loaded = true;
    }
  }

  Future<void> _cargar() async {
    // 1) Config simple del JSON.
    try {
      final f = await _archivo();
      if (await f.exists()) {
        final txt = await f.readAsString();
        if (txt.trim().isNotEmpty) {
          final map = jsonDecode(txt);
          if (map is Map) {
            tema = map['tema'] as String? ?? tema;
            idioma = map['idioma'] as String? ?? idioma;
            sqlCuentaRuta = map['sqlCuentaRuta'] as String? ?? '';
            // Migración: versiones viejas guardaban credenciales acá.
            colabClientId = map['colabClientId'] as String? ?? '';
            colabClientSecret = map['colabClientSecret'] as String? ?? '';
          }
        }
      }
    } catch (e) {
      // Ilegible: se quedan los defaults.
      print('Settings.load error: $e');
    }

    // 2) Credenciales cifradas (o migrarlas del JSON viejo).
    if (!ClaveSesion.hay) return;
    try {
      await _cargarCredenciales();
    } catch (e) {
      print('Settings.credenciales error: $e');
    }
  }

  Future<void> _cargarCredenciales() async {
    final datos = await AppDb.leer('colab_credenciales');
    if (datos == null) {
      if (colabClientId.isNotEmpty || colabClientSecret.isNotEmpty) {
        // Venía en claro del settings.json viejo: se cifra y se limpia.
        await _guardarCredenciales();
        await _guardarAhora();
      }
      return;
    }
    final claro = await CryptoVault.decrypt(datos, masterKey);
    if (claro == null) return;
    final m = jsonDecode(utf8.decode(claro)) as Map<String, Object?>;
    colabClientId = '${m['id'] ?? ''}';
    colabClientSecret = '${m['secret'] ?? ''}';
  }

  Future<void> _guardarCredenciales() async {
    if (!ClaveSesion.hay) return;
    final plano = utf8.encode(jsonEncode({
      'id': colabClientId,
      'secret': colabClientSecret,
    }));
    final cifrado =
        await CryptoVault.encrypt(Uint8List.fromList(plano), masterKey);
    await AppDb.guardar('colab_credenciales', cifrado);
  }

  /// Cambia el tema, avisa a la app y lo persiste.
  Future<void> setTema(String nuevo) async {
    if (tema == nuevo) return;
    tema = nuevo;
    notifyListeners();
    await save();
  }

  Future<void> save() {
    final t = _cola.then((_) async {
      try {
        await _cargando;
      } catch (_) {}
      await _guardarCredenciales();
      await _guardarAhora();
    });
    _cola = t.catchError((_) {});
    return t;
  }

  Future<void> _guardarAhora() async {
    try {
      // Solo config simple: ni pass ni credenciales.
      final map = {
        'tema': tema,
        'idioma': idioma,
        'sqlCuentaRuta': sqlCuentaRuta,
      };
      final f = await _archivo();
      await f.parent.create(recursive: true);
      // Escritura atómica: tmp + rename, así un corte no deja basura.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(map), flush: true);
      // En Windows rename no pisa un archivo existente: se borra antes.
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
      await tmp.rename(f.path);
    } catch (e) {
      print('Settings.save error: $e');
    }
  }

  Future<File> _archivo() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/settings.json');
  }
}
