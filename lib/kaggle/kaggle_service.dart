import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Cuenta de Kaggle: usuario + clave de API.
///
/// - Clave legacy (de kaggle.json): viaja como Basic `user:key`.
/// - Token nuevo (`KGAT_...`, Kaggle → Settings → Access tokens):
///   viaja como Bearer, sin usuario.
///
/// Nunca hardcodear la clave: llega por parámetro (Ajustes de la app,
/// variables de entorno en CLI, etc.).
class KaggleCuenta {
  final String user;
  final String key;

  const KaggleCuenta({required this.user, required this.key});

  bool get esTokenNuevo => key.startsWith('KGAT');
  // Token nuevo: alcanza con la clave. Legacy: usuario + clave.
  bool get completa => esTokenNuevo
      ? key.trim().isNotEmpty
      : user.trim().isNotEmpty && key.trim().isNotEmpty;

  String get auth => esTokenNuevo
      ? 'Bearer $key'
      : 'Basic ${base64Encode(utf8.encode('$user:$key'))}';

  void asegurar() {
    if (!completa) {
      throw ArgumentError('Kaggle: cuenta incompleta (user/key vacíos)');
    }
  }
}

/// Error HTTP de Kaggle con su status, para distinguir un 404 (no
/// existe) de un error de red, auth o servidor.
class KaggleHttpError implements Exception {
  final int status;
  final String mensaje;
  KaggleHttpError(this.status, this.mensaje);

  @override
  String toString() => mensaje;
}

/// Cliente mínimo de la API de Kaggle (v1) para subir y bajar
/// archivos en datasets y modelos, privados o públicos.
///
/// Subida (2 pasos, igual en ambos espacios):
/// 1. `POST /datasets/upload/file/{size}/{modifiedEpoch}` con el
///    archivo como file part → devuelve `token` + `createUrl`.
/// 2. `PUT` del contenido a `createUrl` (azure blob, streaming).
/// Con el token se crea el dataset/modelo o una versión nueva.
///
/// Bajada de dataset: `GET /datasets/download/{owner}/{slug}/{file}`
/// (Kaggle redirige a GCS, que soporta HTTP Range).
/// Bajada de modelo:
/// `GET /models/{owner}/{modelo}/{framework}/{instancia}/{version}/download[/{file}]`.
///
/// Adaptado de un cliente ya probado en uso real; acá la firma acepta
/// una [KaggleCuenta] en vez de user/key sueltos.
class KaggleService {
  KaggleService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _base = 'https://www.kaggle.com/api/v1';
  static const _timeout = Duration(seconds: 60);
  static const _timeoutSubida = Duration(minutes: 30);

  /// 200 GB decimales por espacio (datasets privados y modelos
  /// privados tienen cuota separada).
  static const cuotaPorEspacio = 200000000000;

  /// Slug de Kaggle desde un título: minúsculas, `[a-z0-9-]`.
  static String slugDe(String texto) {
    final s = texto
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return s.isEmpty ? 'dataset' : s;
  }

  static String _nombreBase(File archivo) =>
      archivo.path.split(RegExp(r'[/\\]')).last;

  /// Reintenta solo lo idempotente (GET / PUT del blob) ante timeout
  /// o corte de conexión. Los POST que crean datasets/versiones NO
  /// se reintentan para no duplicar.
  Future<T> _reintentar<T>(Future<T> Function() fn, {int intentos = 3}) async {
    Object? ultimo;
    for (var i = 0; i < intentos; i++) {
      try {
        return await fn();
      } on TimeoutException catch (e) {
        ultimo = e;
      } on http.ClientException catch (e) {
        ultimo = e;
      }
      await Future<void>.delayed(Duration(milliseconds: 400 * (i + 1)));
    }
    throw StateError('Kaggle: sin respuesta tras $intentos intentos ($ultimo)');
  }

  /// Valida la cuenta (GET datasets/list del usuario).
  Future<void> validar(KaggleCuenta cuenta) async {
    cuenta.asegurar();
    final r = await _reintentar(() => _client.get(
          Uri.parse('$_base/datasets/list?group=my&page=1'),
          headers: {'Authorization': cuenta.auth},
        ).timeout(_timeout));
    if (r.statusCode != 200) {
      throw KaggleHttpError(
          r.statusCode, 'Kaggle auth falló (${r.statusCode})');
    }
  }

  // ------------------------------------------------------------- subida

  /// Paso 1+2 de la subida. Devuelve el token para crear el
  /// dataset/modelo o una versión nueva. El contenido va en
  /// streaming, nunca entero en RAM.
  Future<String> subirArchivo({
    required KaggleCuenta cuenta,
    required String nombreRemoto,
    required File archivo,
  }) async {
    cuenta.asegurar();
    final stat = await archivo.stat();
    final modificado = stat.modified.toUtc().millisecondsSinceEpoch ~/ 1000;
    final url = Uri.parse(
      '$_base/datasets/upload/file/${stat.size}/$modificado',
    );
    final req = http.MultipartRequest('POST', url)
      ..headers['Authorization'] = cuenta.auth
      ..fields['fileName'] = nombreRemoto
      ..files.add(http.MultipartFile(
        'file',
        archivo.openRead(),
        stat.size,
        filename: nombreRemoto,
      ));
    final res = await http.Response.fromStream(
        await _client.send(req).timeout(_timeoutSubida));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw KaggleHttpError(res.statusCode,
          'Kaggle upload/file falló (${res.statusCode}): ${res.body}');
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final token = '${decoded['token'] ?? ''}';
    final createUrl = '${decoded['createUrl'] ?? ''}';
    if (token.isEmpty || createUrl.isEmpty) {
      throw StateError('Kaggle no devolvió token/createUrl');
    }

    await _reintentar(() async {
      final put = http.StreamedRequest('PUT', Uri.parse(createUrl))
        ..headers['x-ms-blob-type'] = 'BlockBlob'
        ..contentLength = stat.size;
      final respuesta = _client.send(put);
      await archivo.openRead().pipe(put.sink);
      final r = await http.Response.fromStream(
          await respuesta.timeout(_timeoutSubida));
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw KaggleHttpError(
            r.statusCode, 'Kaggle PUT falló (${r.statusCode}): ${r.body}');
      }
    });
    return token;
  }

  /// Sube [archivo] a un dataset: crea versión nueva si el dataset
  /// ya existe, o lo crea si no (solo ante 404/403 de la versión).
  /// Devuelve el slug del dataset (`owner/slug` para descargar).
  Future<String> subirDataset({
    required KaggleCuenta cuenta,
    required String titulo,
    String? slug,
    required File archivo,
    String? nombreRemoto,
    String notas = 'version inicial',
    bool privado = true,
  }) async {
    final slugFinal = slug ?? slugDe(titulo);
    final token = await subirArchivo(
      cuenta: cuenta,
      nombreRemoto: nombreRemoto ?? _nombreBase(archivo),
      archivo: archivo,
    );
    try {
      await crearVersion(
        cuenta: cuenta,
        slug: slugFinal,
        token: token,
        notas: notas,
        privado: privado,
      );
    } on KaggleHttpError catch (e) {
      if (e.status != 404 && e.status != 403) rethrow;
      await crearDataset(
        cuenta: cuenta,
        titulo: titulo,
        slug: slugFinal,
        token: token,
        privado: privado,
      );
    }
    return slugFinal;
  }

  /// Sube [archivo] a un modelo: crea versión nueva de la instancia
  /// si ya existe, o crea modelo + instancia si no. Devuelve el slug.
  Future<String> subirModelo({
    required KaggleCuenta cuenta,
    required String titulo,
    String? slug,
    required File archivo,
    String? nombreRemoto,
    String instanciaSlug = 'main',
    String framework = 'other',
    String notas = 'version inicial',
    bool privado = true,
  }) async {
    final slugFinal = slug ?? slugDe(titulo);
    final token = await subirArchivo(
      cuenta: cuenta,
      nombreRemoto: nombreRemoto ?? _nombreBase(archivo),
      archivo: archivo,
    );
    try {
      await crearVersionModelo(
        cuenta: cuenta,
        modelSlug: slugFinal,
        instanciaSlug: instanciaSlug,
        framework: framework,
        token: token,
        notas: notas,
      );
    } on KaggleHttpError catch (e) {
      if (e.status != 404 && e.status != 403) rethrow;
      await crearModelo(
        cuenta: cuenta,
        titulo: titulo,
        slug: slugFinal,
        privado: privado,
      );
      await crearInstanciaModelo(
        cuenta: cuenta,
        modelSlug: slugFinal,
        instanciaSlug: instanciaSlug,
        framework: framework,
        token: token,
        descripcion: notas,
      );
    }
    return slugFinal;
  }

  // ------------------------------------------------------- datasets (API)

  Future<String> crearDataset({
    required KaggleCuenta cuenta,
    required String titulo,
    required String slug,
    required String token,
    bool privado = true,
  }) async {
    cuenta.asegurar();
    final body = jsonEncode({
      'title': titulo,
      'slug': slug,
      'ownerSlug': cuenta.user,
      'licenseName': 'CC0-1.0',
      'isPrivate': privado,
      'convertToCsv': false,
      'files': [
        {'token': token},
      ],
    });
    final r = await _client.post(
      Uri.parse('$_base/datasets/create/new'),
      headers: {
        'Authorization': cuenta.auth,
        'Content-Type': 'application/json',
      },
      body: body,
    ).timeout(_timeout);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw KaggleHttpError(
          r.statusCode, 'Kaggle create/new falló (${r.statusCode}): ${r.body}');
    }
    return r.body;
  }

  Future<String> crearVersion({
    required KaggleCuenta cuenta,
    required String slug,
    required String token,
    required String notas,
    bool privado = true,
  }) async {
    cuenta.asegurar();
    final body = jsonEncode({
      'versionNotes': notas,
      'isPrivate': privado,
      'convertToCsv': false,
      'deleteOldVersions': false,
      'files': [
        {'token': token},
      ],
    });
    final r = await _client.post(
      Uri.parse('$_base/datasets/create/version/${cuenta.user}/$slug'),
      headers: {
        'Authorization': cuenta.auth,
        'Content-Type': 'application/json',
      },
      body: body,
    ).timeout(_timeout);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw KaggleHttpError(r.statusCode,
          'Kaggle create/version falló (${r.statusCode}): ${r.body}');
    }
    return r.body;
  }

  // --------------------------------------------------------- modelos (API)

  /// Crea un modelo (contenedor de instancias) en el espacio de modelos.
  Future<String> crearModelo({
    required KaggleCuenta cuenta,
    required String titulo,
    required String slug,
    bool privado = true,
  }) async {
    cuenta.asegurar();
    final r = await _client.post(
      Uri.parse('$_base/models/create/new'),
      headers: {
        'Authorization': cuenta.auth,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'ownerSlug': cuenta.user,
        'title': titulo,
        'slug': slug,
        'subtitle': titulo,
        'description': titulo,
        'isPrivate': privado,
        'licenseName': 'Apache 2.0',
      }),
    ).timeout(_timeout);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw KaggleHttpError(
          r.statusCode, 'Kaggle models/create/new (${r.statusCode}): ${r.body}');
    }
    return r.body;
  }

  /// Crea una instancia (variación) del modelo con el archivo subido.
  Future<String> crearInstanciaModelo({
    required KaggleCuenta cuenta,
    required String modelSlug,
    required String instanciaSlug,
    required String framework,
    required String token,
    String descripcion = '',
  }) async {
    cuenta.asegurar();
    final r = await _client.post(
      Uri.parse('$_base/models/${cuenta.user}/$modelSlug/create/instance'),
      headers: {
        'Authorization': cuenta.auth,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'ownerSlug': cuenta.user,
        'modelSlug': modelSlug,
        'instanceSlug': instanciaSlug,
        'framework': framework,
        'licenseName': 'Apache 2.0',
        'overview': descripcion,
        'usage': 'uploaded file',
        'files': [
          {'token': token},
        ],
      }),
    ).timeout(_timeout);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw KaggleHttpError(r.statusCode,
          'Kaggle models/create/instance (${r.statusCode}): ${r.body}');
    }
    return r.body;
  }

  /// Crea una versión nueva de la instancia del modelo.
  Future<String> crearVersionModelo({
    required KaggleCuenta cuenta,
    required String modelSlug,
    required String instanciaSlug,
    required String framework,
    required String token,
    required String notas,
  }) async {
    cuenta.asegurar();
    final r = await _client.post(
      Uri.parse('$_base/models/${cuenta.user}/$modelSlug/$framework/'
          '$instanciaSlug/create/version'),
      headers: {
        'Authorization': cuenta.auth,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'ownerSlug': cuenta.user,
        'modelSlug': modelSlug,
        'instanceSlug': instanciaSlug,
        'framework': framework,
        'versionNotes': notas,
        'files': [
          {'token': token},
        ],
      }),
    ).timeout(_timeout);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw KaggleHttpError(r.statusCode,
          'Kaggle models/create/version (${r.statusCode}): ${r.body}');
    }
    return r.body;
  }

  // ------------------------------------------------------------- bajada

  Future<void> _descargar(
      String url, KaggleCuenta cuenta, File destino) async {
    cuenta.asegurar();
    await _reintentar(() async {
      final req = http.Request('GET', Uri.parse(url))
        ..headers['Authorization'] = cuenta.auth;
      final res = await _client.send(req).timeout(_timeoutSubida);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        String cuerpo = '';
        try {
          cuerpo = await res.stream.transform(utf8.decoder).join();
        } catch (_) {}
        throw KaggleHttpError(
            res.statusCode, 'Kaggle download falló (${res.statusCode}): $cuerpo');
      }
      await destino.parent.create(recursive: true);
      await res.stream.pipe(destino.openWrite());
    });
  }

  /// Baja un archivo de dataset entero, en streaming.
  Future<void> descargarArchivoDataset({
    required KaggleCuenta cuenta,
    required String datasetSlug,
    required String archivo,
    required File destino,
    String? owner,
  }) =>
      _descargar(
        '$_base/datasets/download/${owner ?? cuenta.user}/$datasetSlug/$archivo',
        cuenta,
        destino,
      );

  /// Baja un archivo puntual de una versión de modelo
  /// (`.../{version}/download/{archivo}`). Sin [archivo] la API
  /// devuelve el archivo completo de la versión: usá
  /// [descargarModeloZip].
  Future<void> descargarArchivoModelo({
    required KaggleCuenta cuenta,
    required String modelSlug,
    required String framework,
    required String instanciaSlug,
    required int version,
    required String archivo,
    required File destino,
    String? owner,
  }) =>
      _descargar(
        '$_base/models/${owner ?? cuenta.user}/$modelSlug/$framework/'
        '$instanciaSlug/$version/download/$archivo',
        cuenta,
        destino,
      );

  /// Baja la versión entera del modelo (zip/tar según la API).
  Future<void> descargarModeloZip({
    required KaggleCuenta cuenta,
    required String modelSlug,
    required String framework,
    required String instanciaSlug,
    required int version,
    required File destino,
    String? owner,
  }) =>
      _descargar(
        '$_base/models/${owner ?? cuenta.user}/$modelSlug/$framework/'
        '$instanciaSlug/$version/download',
        cuenta,
        destino,
      );

  /// GET siguiendo redirects A MANO: Kaggle responde 302 a una URL
  /// firmada de GCS; el Range sobrevive y la Authorization NO viaja a
  /// Google (solo va en el primer pedido a kaggle.com).
  Future<http.Response> _getConRedirect(Uri url, String auth,
      {String? range}) async {
    var actual = url;
    for (var salto = 0; salto <= 5; salto++) {
      final req = http.Request('GET', actual)..followRedirects = false;
      if (salto == 0) req.headers['Authorization'] = auth;
      if (range != null) req.headers['Range'] = range;
      final res = await _client.send(req).timeout(_timeoutSubida);
      if ([301, 302, 303, 307, 308].contains(res.statusCode)) {
        final destino = res.headers['location'];
        await res.stream.drain<void>();
        if (destino == null || destino.isEmpty) {
          throw KaggleHttpError(
              res.statusCode, 'Kaggle redirect sin Location');
        }
        actual = actual.resolve(destino);
        continue;
      }
      return http.Response.fromStream(res);
    }
    throw KaggleHttpError(0, 'Kaggle: demasiados redirects');
  }

  Uri _urlArchivoDataset(
          KaggleCuenta cuenta, String datasetSlug, String archivo,
          String? owner) =>
      Uri.parse(
          '$_base/datasets/download/${owner ?? cuenta.user}/$datasetSlug/$archivo');

  /// Total de bytes del archivo remoto con `Range: bytes=0-0`:
  /// GCS responde 206 con `Content-Range: bytes 0-0/<total>`.
  /// Si el server ignora Range (200), total = largo del cuerpo.
  Future<int> totalArchivoDataset({
    required KaggleCuenta cuenta,
    required String datasetSlug,
    required String archivo,
    String? owner,
  }) async {
    cuenta.asegurar();
    final r = await _getConRedirect(
        _urlArchivoDataset(cuenta, datasetSlug, archivo, owner), cuenta.auth,
        range: 'bytes=0-0');
    if (r.statusCode == 206) {
      final cr = r.headers['content-range'] ?? '';
      final total = int.tryParse(cr.split('/').last.trim());
      if (total != null) return total;
      throw KaggleHttpError(
          r.statusCode, 'Kaggle: Content-Range sin total ($cr)');
    }
    if (r.statusCode == 200) return r.bodyBytes.length;
    throw KaggleHttpError(r.statusCode,
        'Kaggle download falló (${r.statusCode}): ${r.body}');
  }

  /// Lee [largo] bytes desde [inicio] de un archivo de dataset.
  /// Kaggle redirige (302) a GCS, que soporta HTTP Range y responde
  /// 206 con largo exacto. Si el server ignora el Range (200), se
  /// recorta acá en RAM. Útil para pedir trozos sin bajar el entero.
  Future<Uint8List> leerRangoDataset({
    required KaggleCuenta cuenta,
    required String datasetSlug,
    required String archivo,
    required int inicio,
    required int largo,
    String? owner,
  }) async {
    cuenta.asegurar();
    if (inicio < 0 || largo < 0) {
      throw ArgumentError('Kaggle: rango inválido');
    }
    if (largo == 0) return Uint8List(0);
    final r = await _getConRedirect(
        _urlArchivoDataset(cuenta, datasetSlug, archivo, owner), cuenta.auth,
        range: 'bytes=$inicio-${inicio + largo - 1}');
    if (r.statusCode == 206) {
      if (r.bodyBytes.length != largo) {
        throw KaggleHttpError(r.statusCode,
            'Kaggle Range incompleto (${r.bodyBytes.length} de $largo)');
      }
      return Uint8List.fromList(r.bodyBytes);
    }
    if (r.statusCode == 200) {
      if (inicio + largo > r.bodyBytes.length) {
        throw KaggleHttpError(
            r.statusCode, 'Kaggle: el archivo remoto es más corto');
      }
      return Uint8List.sublistView(r.bodyBytes, inicio, inicio + largo);
    }
    throw KaggleHttpError(r.statusCode,
        'Kaggle download falló (${r.statusCode}): ${r.body}');
  }

  /// Descarga por rangos [desde, hasta) a [destino], en bloques de
  /// [bloque] bytes (8 MiB por defecto) escribiendo a disco, con
  /// reintento por bloque. Si [destino] ya existe con un parcial del
  /// mismo rango, reanuda desde ahí. [hasta] null = hasta el final
  /// (se consulta el total con bytes=0-0). Devuelve bytes bajados en
  /// esta corrida; [onProgreso] recibe (bajadosDelRango, totalRango).
  Future<int> descargarRangoDataset({
    required KaggleCuenta cuenta,
    required String datasetSlug,
    required String archivo,
    required File destino,
    int desde = 0,
    int? hasta,
    String? owner,
    int bloque = 8 * 1024 * 1024,
    int reintentos = 3,
    void Function(int bajados, int total)? onProgreso,
  }) async {
    cuenta.asegurar();
    if (desde < 0 || bloque <= 0) {
      throw ArgumentError('Kaggle: rango/bloque inválido');
    }
    final fin = hasta ??
        await totalArchivoDataset(
            cuenta: cuenta,
            datasetSlug: datasetSlug,
            archivo: archivo,
            owner: owner);
    if (fin <= desde) {
      throw ArgumentError('Kaggle: rango vacío ($desde..$fin)');
    }
    final totalRango = fin - desde;
    await destino.parent.create(recursive: true);
    var ya = 0;
    if (await destino.exists()) {
      final len = await destino.length();
      if (len > 0 && len < totalRango) ya = len;
    }
    final sink = destino.openWrite(
        mode: ya > 0 ? FileMode.append : FileMode.write);
    var bajados = ya;
    onProgreso?.call(bajados, totalRango);
    try {
      while (bajados < totalRango) {
        final inicio = desde + bajados;
        final largo =
            bloque < totalRango - bajados ? bloque : totalRango - bajados;
        Uint8List? datos;
        Object? ultimoError;
        for (var intento = 0; intento < reintentos && datos == null; intento++) {
          try {
            datos = await leerRangoDataset(
                cuenta: cuenta,
                datasetSlug: datasetSlug,
                archivo: archivo,
                inicio: inicio,
                largo: largo,
                owner: owner);
          } catch (e) {
            ultimoError = e;
            if (intento + 1 < reintentos) {
              await Future<void>.delayed(
                  Duration(milliseconds: 400 * (intento + 1)));
            }
          }
        }
        if (datos == null) {
          throw StateError(
              'Kaggle: bloque en $inicio falló tras $reintentos '
              'intentos ($ultimoError). Reintentá: reanuda solo.');
        }
        sink.add(datos);
        await sink.flush();
        bajados += datos.length;
        onProgreso?.call(bajados, totalRango);
      }
    } finally {
      await sink.close();
    }
    return bajados - ya;
  }

  // -------------------------------------------------------------- espacio

  /// Espacio usado (bytes) de datasets y modelos privados.
  /// Probado con token nuevo KGAT; con clave legacy usar la API
  /// clásica de kagglehub/kaggle-api.
  Future<({int datasets, int modelos})> espacioUsado(
      KaggleCuenta cuenta) async {
    cuenta.asegurar();
    final ds = await _paged(
        cuenta, '/api/v1/datasets/list', {'user': cuenta.user}, 'datasets');
    final usadoDs = ds.where(_privado).fold<int>(0, (a, d) => a + _tam(d));
    final mo = await _paged(
        cuenta, '/api/v1/models/list', {'owner': cuenta.user}, 'models');
    final usadoMo = mo.where(_privado).fold<int>(0, (a, m) {
      var total = _tam(m);
      if (total == 0) {
        for (final i in (m['instances'] as List? ?? [])) {
          if (i is Map) total += _tam(i);
        }
      }
      return a + total;
    });
    return (datasets: usadoDs, modelos: usadoMo);
  }

  static bool _privado(Map m) =>
      m['isPrivate'] == true || m['is_private'] == true;

  static int _tam(Map m) {
    for (final k in ['totalBytes', 'total_bytes', 'totalSize', 'total_size']) {
      final v = m[k];
      if (v is num) return v.toInt();
    }
    return 0;
  }

  Future<List<Map<String, dynamic>>> _paged(KaggleCuenta cuenta,
      String path, Map<String, String> params, String key) async {
    final items = <Map<String, dynamic>>[];
    var pageToken = '';
    while (true) {
      final q = {
        ...params,
        'pageSize': '100',
        if (pageToken.isNotEmpty) 'pageToken': pageToken,
      };
      final url =
          Uri.parse('https://www.kaggle.com$path').replace(queryParameters: q);
      final r = await _client.get(url, headers: {
        'Authorization': cuenta.auth,
        'Accept': 'application/json',
      }).timeout(_timeout);
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw KaggleHttpError(
            r.statusCode, 'Kaggle REST ${r.statusCode}: ${r.body}');
      }
      final data = jsonDecode(r.body);
      if (data is List) {
        items.addAll(
            data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
        return items;
      }
      final mapa = data as Map<String, dynamic>;
      items.addAll((mapa[key] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)));
      pageToken = '${mapa['nextPageToken'] ?? ''}';
      if (pageToken.isEmpty) return items;
    }
  }

  void cerrar() => _client.close();
}
