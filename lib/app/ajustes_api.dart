import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../services/crypto_vault.dart';
import '../services/settings.dart';
import '../translate/proveedor.dart';

/// Ajustes del laboratorio: endpoint/modelo/claves.
///
/// Lo no sensible (URL, modelo, idiomas) va en claro; `apiKey`, `hfToken`
/// y `kaggleKey` se guardan cifradas con [CryptoVault] y la master de
/// [Settings] (el mismo esquema que las cuentas de Colab), en
/// `ajustes_api.json` dentro del directorio de soporte.
class AjustesApi {
  static final AjustesApi instancia = AjustesApi._();

  AjustesApi._();

  String baseUrl = 'https://openrouter.ai/api/v1';
  String modelo = '';
  String apiKey = '';
  String hfToken = '';
  String kaggleUser = '';
  String kaggleKey = '';
  String idiomaOrigen = 'en';
  String idiomaDestino = 'es';

  /// Último problema al leer/guardar (se muestra en Ajustes).
  String ultimoAviso = '';

  ConfigProveedor get proveedor => ConfigProveedor(
        baseUrl: baseUrl,
        apiKey: apiKey,
        modelo: modelo,
      );

  File? _archivo;

  String get _pass => Settings.instance.masterKey;

  Future<File> _ruta() async {
    final ya = _archivo;
    if (ya != null) return ya;
    final dir = await getApplicationSupportDirectory();
    return _archivo = File('${dir.path}/ajustes_api.json');
  }

  Future<void> cargar() async {
    final f = await _ruta();
    if (!await f.exists()) return;
    try {
      final m = jsonDecode(await f.readAsString()) as Map<String, Object?>;
      baseUrl = '${m['baseUrl'] ?? baseUrl}';
      modelo = '${m['modelo'] ?? modelo}';
      kaggleUser = '${m['kaggleUser'] ?? kaggleUser}';
      idiomaOrigen = '${m['idiomaOrigen'] ?? idiomaOrigen}';
      idiomaDestino = '${m['idiomaDestino'] ?? idiomaDestino}';

      // Compatibilidad: versiones viejas guardaban las claves en claro.
      apiKey = '${m['apiKey'] ?? ''}';
      hfToken = '${m['hfToken'] ?? ''}';
      kaggleKey = '${m['kaggleKey'] ?? ''}';

      final b64 = '${m['secretos'] ?? ''}';
      if (b64.isNotEmpty) {
        final claro = await CryptoVault.decrypt(base64Decode(b64), _pass);
        if (claro == null) {
          ultimoAviso = 'No se pudieron descifrar las claves guardadas '
              '(master distinta o archivo alterado)';
        } else {
          final s = jsonDecode(utf8.decode(claro)) as Map<String, Object?>;
          apiKey = '${s['apiKey'] ?? ''}';
          hfToken = '${s['hfToken'] ?? ''}';
          kaggleKey = '${s['kaggleKey'] ?? ''}';
        }
      }
    } catch (e) {
      ultimoAviso = 'Ajustes ilegibles: $e';
    }
  }

  Future<void> guardar() async {
    final f = await _ruta();
    await f.parent.create(recursive: true);

    final secretos = utf8.encode(jsonEncode({
      'apiKey': apiKey,
      'hfToken': hfToken,
      'kaggleKey': kaggleKey,
    }));
    final cifrado =
        await CryptoVault.encrypt(Uint8List.fromList(secretos), _pass);

    final mapa = <String, Object?>{
      'baseUrl': baseUrl,
      'modelo': modelo,
      'kaggleUser': kaggleUser,
      'idiomaOrigen': idiomaOrigen,
      'idiomaDestino': idiomaDestino,
      'secretos': base64Encode(cifrado),
    };

    // Escritura atómica: tmp + rename.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(mapa), flush: true);
    if (await f.exists()) {
      try {
        await f.delete();
      } catch (_) {}
    }
    await tmp.rename(f.path);
    ultimoAviso = '';
  }
}
