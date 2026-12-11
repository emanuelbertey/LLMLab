import 'dart:convert';
import 'dart:io';

/// Cliente Kaggle minimo: solo token Bearer, sin CLI de Python.
/// Token: kaggle.com -> Settings -> API -> Create New Token.
/// Uso: KAGGLE_API_TOKEN=... dart run bin/cuota.dart
class Kaggle {
  Kaggle(this.token);
  final String token;
  final _http = HttpClient();

  static Kaggle desdeEntorno() {
    final t = Platform.environment['KAGGLE_API_TOKEN'] ?? '';
    if (t.isEmpty) {
      stderr.writeln('Falta KAGGLE_API_TOKEN');
      exit(2);
    }
    return Kaggle(t);
  }

  /// Mismo endpoint que usa el CLI oficial:
  /// POST https://api.kaggle.com/v1/<servicio>/<metodo>
  Future<Map<String, dynamic>> call(
      String servicio, String metodo, Map<String, dynamic> cuerpo) async {
    final req = await _http
        .postUrl(Uri.parse('https://api.kaggle.com/v1/$servicio/$metodo'));
    req.headers.contentType = ContentType.json;
    req.headers.set('Authorization', 'Bearer $token');
    req.write(jsonEncode(cuerpo));
    final resp = await req.close();
    final texto = await resp.transform(utf8.decoder).join();
    if (resp.statusCode >= 400) {
      throw HttpException('HTTP ${resp.statusCode}: $texto');
    }
    return texto.isEmpty ? {} : jsonDecode(texto) as Map<String, dynamic>;
  }

  /// Cuota semanal GPU/TPU (kaggle quota).
  Future<Map<String, dynamic>> cuota() =>
      call('kernels.KernelsApiService', 'GetAcceleratorQuotaStatistics', {});

  /// Sube/actualiza un kernel y lo corre: cada push crea una version nueva.
  /// acelerador: null (CPU), 'NvidiaTeslaT4', 'TpuV5E8', etc.
  /// correr=false equivale a --no-run (Quick Save, nueva version sin correr).
  Future<Map<String, dynamic>> pushKernel({
    required String slug, // owner/nombre
    required String titulo,
    required String codigo, // .py o .ipynb como texto
    bool notebook = false,
    String? acelerador,
    bool correr = true,
    List<String> datasets = const [],
  }) =>
      call('kernels.KernelsApiService', 'SaveKernel', {
        'slug': slug,
        'newTitle': titulo,
        'text': codigo,
        'language': 'python',
        'kernelType': notebook ? 'notebook' : 'script',
        'isPrivate': true,
        'enableGpu': acelerador?.startsWith('Nvidia') ?? false,
        'enableTpu': acelerador?.startsWith('Tpu') ?? false,
        'enableInternet': true,
        if (acelerador != null) 'machineShape': acelerador,
        'datasetDataSources': datasets,
        if (!correr) 'kernelExecutionType': 'QUICK_SAVE',
      });

  /// Estado de la ultima corrida (o de una version: owner/slug/3).
  Future<Map<String, dynamic>> estadoKernel(String owner, String slug,
          {int? version}) =>
      call('kernels.KernelsApiService', 'GetKernelSessionStatus', {
        'userName': owner,
        'kernelSlug': slug,
        if (version != null) 'versionLabel': '$version',
      });

  /// Log persistido + archivos de salida de la ultima corrida.
  Future<Map<String, dynamic>> salidaKernel(String owner, String slug) => call(
      'kernels.KernelsApiService',
      'ListKernelSessionOutput',
      {'userName': owner, 'kernelSlug': slug});

  /// Logs en vivo (SSE) mientras corre; al terminar devuelve el log guardado.
  Stream<String> logsEnVivo(String owner, String slug) async* {
    final req = await _http.getUrl(Uri.parse(
        'https://www.kaggle.com/api/v1/kernels/logs/stream/$owner/$slug'));
    req.headers.set('Authorization', 'Bearer $token');
    req.headers.set('Accept', 'text/event-stream, */*');
    final resp = await req.close();
    yield* resp.transform(utf8.decoder).transform(const LineSplitter());
  }

  /// Sube un archivo y devuelve su token para crear/versionar datasets.
  Future<String> subirArchivo(File archivo) async {
    final bytes = await archivo.length();
    final inicio = await call('blobs.BlobApiService', 'StartBlobUpload', {
      'type': 'DATASET',
      'name': archivo.uri.pathSegments.last,
      'contentLength': bytes,
      'lastModifiedEpochSeconds':
          archivo.lastModifiedSync().millisecondsSinceEpoch ~/ 1000,
    });
    final url = inicio['createUrl'] as String;
    final put = await _http.putUrl(Uri.parse(url));
    put.headers.contentLength = bytes;
    put.headers.set('Content-Range', 'bytes 0-${bytes - 1}/$bytes');
    await put.addStream(archivo.openRead());
    final resp = await put.close();
    await resp.drain<void>();
    if (resp.statusCode >= 400) {
      throw HttpException('Subida fallo: HTTP ${resp.statusCode}');
    }
    return inicio['token'] as String;
  }

  /// Crea dataset privado nuevo (kaggle datasets create).
  Future<Map<String, dynamic>> crearDataset({
    required String owner,
    required String slug,
    required String titulo,
    required List<File> archivos,
  }) async {
    final tokens = [for (final a in archivos) await subirArchivo(a)];
    return call('datasets.DatasetApiService', 'CreateDataset', {
      'ownerSlug': owner,
      'slug': slug,
      'title': titulo,
      'licenseName': 'CC0-1.0',
      'isPrivate': true,
      'files': [
        for (final t in tokens) {'token': t}
      ],
    });
  }

  /// Nueva version de un dataset existente (kaggle datasets version -m).
  Future<Map<String, dynamic>> versionDataset({
    required String owner,
    required String slug,
    required String notas,
    required List<File> archivos,
  }) async {
    final tokens = [for (final a in archivos) await subirArchivo(a)];
    return call('datasets.DatasetApiService', 'CreateDatasetVersion', {
      'ownerSlug': owner,
      'datasetSlug': slug,
      'body': {
        'versionNotes': notas,
        'files': [
          for (final t in tokens) {'token': t}
        ],
      },
    });
  }

  /// Lista tus modelos (kaggle models list --owner).
  Future<Map<String, dynamic>> modelos(String owner) =>
      call('models.ModelApiService', 'ListModels', {'owner': owner});
}
