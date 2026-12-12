import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../services/crypto_vault.dart';
import '../services/settings.dart';
import '../translate/proveedor.dart';

/// Un modelo/proveedor con sus propias claves (varias por modelo:
/// una activa, el resto de reserva para rotar a mano).
class PerfilModelo {
  String id;
  String nombre;
  String baseUrl;
  String modelo;
  List<String> apiKeys;
  int activa;

  PerfilModelo({
    required this.id,
    required this.nombre,
    required this.baseUrl,
    required this.modelo,
    List<String>? apiKeys,
    this.activa = 0,
  }) : apiKeys = apiKeys ?? <String>[];

  String get apiKeyActiva => apiKeys.isEmpty
      ? ''
      : apiKeys[activa.clamp(0, apiKeys.length - 1)];

  Map<String, Object?> toPlano() => {
        'id': id,
        'nombre': nombre,
        'baseUrl': baseUrl,
        'modelo': modelo,
        'activa': activa,
      };

  factory PerfilModelo.fromPlano(Map<String, Object?> m) => PerfilModelo(
        id: '${m['id'] ?? ''}',
        nombre: '${m['nombre'] ?? 'Modelo'}',
        baseUrl: '${m['baseUrl'] ?? 'https://openrouter.ai/api/v1'}',
        modelo: '${m['modelo'] ?? ''}',
        activa: (m['activa'] as num?)?.toInt() ?? 0,
      );
}

/// Ajustes: perfiles de modelo (con sus claves), HF y Kaggle por
/// separado. En `ajustes_api.json` (directorio de soporte) lo no
/// sensible va en claro; las claves van cifradas con [CryptoVault] y
/// la master de [Settings] en el bloque `secretos`.
///
/// Compatibilidad: `baseUrl`/`modelo`/`apiKey` leen y escriben el
/// perfil en uso, así el resto de la app no cambia.
class AjustesApi {
  static final AjustesApi instancia = AjustesApi._();

  AjustesApi._();

  List<PerfilModelo> perfiles = [];
  String _perfilActivoId = '';
  String hfToken = '';
  String kaggleUser = '';
  String kaggleKey = '';
  String idiomaOrigen = 'en';
  String idiomaDestino = 'es';

  /// Último problema al leer/guardar (se muestra en Ajustes).
  String ultimoAviso = '';

  PerfilModelo get perfilActivo {
    if (perfiles.isEmpty) {
      perfiles.add(PerfilModelo(
        id: 'principal',
        nombre: 'Proveedor',
        baseUrl: 'https://openrouter.ai/api/v1',
        modelo: '',
      ));
    }
    for (final p in perfiles) {
      if (p.id == _perfilActivoId) return p;
    }
    return perfiles.first;
  }

  String get perfilActivoId => perfilActivo.id;

  set perfilActivoId(String id) => _perfilActivoId = id;

  String get baseUrl => perfilActivo.baseUrl;
  set baseUrl(String v) => perfilActivo.baseUrl = v;

  String get modelo => perfilActivo.modelo;
  set modelo(String v) => perfilActivo.modelo = v;

  String get apiKey => perfilActivo.apiKeyActiva;
  set apiKey(String v) {
    final p = perfilActivo;
    if (p.apiKeys.isEmpty) {
      p.apiKeys.add(v);
    } else {
      p.apiKeys[p.activa.clamp(0, p.apiKeys.length - 1)] = v;
    }
  }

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
      kaggleUser = '${m['kaggleUser'] ?? kaggleUser}';
      idiomaOrigen = '${m['idiomaOrigen'] ?? idiomaOrigen}';
      idiomaDestino = '${m['idiomaDestino'] ?? idiomaDestino}';

      // Planos: perfiles nuevos, o el formato viejo de un solo modelo.
      final legacyBase = '${m['baseUrl'] ?? 'https://openrouter.ai/api/v1'}';
      final legacyModelo = '${m['modelo'] ?? ''}';
      var legacyKey = '${m['apiKey'] ?? ''}';
      hfToken = '${m['hfToken'] ?? ''}';
      kaggleKey = '${m['kaggleKey'] ?? ''}';

      perfiles = [];
      final listaPlana = m['perfiles'];
      if (listaPlana is List) {
        for (final e in listaPlana) {
          if (e is Map) {
            perfiles.add(PerfilModelo.fromPlano(e.cast<String, Object?>()));
          }
        }
      }
      _perfilActivoId = '${m['perfilActivoId'] ?? ''}';

      final b64 = '${m['secretos'] ?? ''}';
      if (b64.isNotEmpty) {
        final claro = await CryptoVault.decrypt(base64Decode(b64), _pass);
        if (claro == null) {
          ultimoAviso = 'No se pudieron descifrar las claves guardadas '
              '(master distinta o archivo alterado)';
        } else {
          final s = jsonDecode(utf8.decode(claro)) as Map<String, Object?>;
          hfToken = '${s['hfToken'] ?? hfToken}';
          kaggleKey = '${s['kaggleKey'] ?? kaggleKey}';
          legacyKey = '${s['apiKey'] ?? legacyKey}';
          final listaClaves = s['perfiles'];
          if (listaClaves is List) {
            for (final e in listaClaves) {
              if (e is! Map) continue;
              final em = e.cast<String, Object?>();
              final id = '${em['id'] ?? ''}';
              for (final p in perfiles) {
                if (p.id == id) {
                  final claves = em['apiKeys'];
                  if (claves is List) {
                    p.apiKeys = claves
                        .map((c) => '$c')
                        .where((c) => c.isNotEmpty)
                        .toList();
                  }
                }
              }
            }
          }
        }
      }

      if (perfiles.isEmpty) {
        perfiles.add(PerfilModelo(
          id: 'principal',
          nombre: 'Proveedor',
          baseUrl: legacyBase,
          modelo: legacyModelo,
          apiKeys: legacyKey.isEmpty ? null : [legacyKey],
        ));
      }
      final activo = perfilActivo;
      if (activo.apiKeys.isEmpty && legacyKey.isNotEmpty) {
        activo.apiKeys = [legacyKey];
      }
    } catch (e) {
      ultimoAviso = 'Ajustes ilegibles: $e';
    }
  }

  Future<void> guardar() async {
    final f = await _ruta();
    await f.parent.create(recursive: true);
    final activo = perfilActivo;

    final secretos = utf8.encode(jsonEncode({
      'perfiles': [
        for (final p in perfiles) {'id': p.id, 'apiKeys': p.apiKeys}
      ],
      'apiKey': activo.apiKeyActiva,
      'hfToken': hfToken,
      'kaggleKey': kaggleKey,
    }));
    final cifrado =
        await CryptoVault.encrypt(Uint8List.fromList(secretos), _pass);

    final mapa = <String, Object?>{
      'perfiles': [for (final p in perfiles) p.toPlano()],
      'perfilActivoId': activo.id,
      'baseUrl': activo.baseUrl,
      'modelo': activo.modelo,
      'kaggleUser': kaggleUser,
      'idiomaOrigen': idiomaOrigen,
      'idiomaDestino': idiomaDestino,
      'secretos': base64Encode(cifrado),
    };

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
