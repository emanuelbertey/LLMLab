import 'dart:convert';

import '../dataset/modelo.dart';
import '../dataset/repositorio.dart';
import 'prompts.dart';
import 'proveedor.dart';

class ProgresoTraduccion {
  final int hechas;
  final int total;
  final String? mensaje;

  const ProgresoTraduccion({
    required this.hechas,
    required this.total,
    this.mensaje,
  });

  double get fraccion => total == 0 ? 0 : hechas / total;
}

class ResultadoValidacion {
  final double similitudMedia;
  final List<({int indice, double puntaje})> muestras;

  const ResultadoValidacion({
    required this.similitudMedia,
    required this.muestras,
  });
}

/// Traduce un JSONL de un idioma a otro con checkpoint.
///
/// Si `rutaSalida` ya existe, cuenta sus líneas y reanuda desde ahí:
/// nunca repite lo ya traducido.
class TraductorDataset {
  final ProveedorChat proveedor;

  TraductorDataset(this.proveedor);

  Future<int> ejecutar({
    required String rutaEntrada,
    required String rutaSalida,
    int limite = 0,
    void Function(ProgresoTraduccion)? progreso,
    bool Function()? cancelado,
    bool Function()? pausado,
    String idiomaOrigen = 'inglés',
    String idiomaDestino = 'español neutro',
    String codigoDestino = 'es',
  }) async {
    var filas = await RepositorioDataset.leer(rutaEntrada);
    if (limite > 0) filas = filas.take(limite).toList();
    final hechas = await RepositorioDataset.contar(rutaSalida);
    if (hechas >= filas.length) return 0;

    var nuevas = 0;
    for (var i = hechas; i < filas.length; i++) {
      // Pausa real (botón de la guía): espera entre filas, sin perder
      // el checkpoint; cancelar también sale de la pausa.
      while ((pausado?.call() ?? false) && !(cancelado?.call() ?? false)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (cancelado?.call() ?? false) break;
      try {
        final trad = await _traducirFila(
            filas[i],
            Prompts.traduccionEntre(idiomaOrigen, idiomaDestino),
            codigoDestino);
        // Append as it goes: each row is written to disk before the next.
        await RepositorioDataset.agregar(rutaSalida, [trad],
            origin: 'translation', generator: 'model');
        nuevas++;
      } catch (e) {
        // A failed row does not lose the rest: it stops and keeps what
        // was already saved (the checkpoint resumes from here).
        progreso?.call(ProgresoTraduccion(
            hechas: i, total: filas.length, mensaje: 'ERROR fila $i: $e'));
        break;
      }
      progreso?.call(ProgresoTraduccion(hechas: i + 1, total: filas.length));
    }
    return nuevas;
  }

  /// Translates one row. For a conversation (`messages`) only the content
  /// of each message is translated: the `role` (user/assistant/system) is
  /// kept as is.
  Future<FilaDataset> _traducirFila(
    FilaDataset fila,
    String plantilla,
    String idioma,
  ) async {
    if (fila.isChat) {
      final mensajes = <Map<String, Object?>>[];
      for (final m in fila.messages) {
        final role = '${m['role'] ?? 'user'}';
        final contenido = '${m['content'] ?? ''}';
        // Roles are never translated; only the prompt text and the answer.
        if (contenido.trim().isEmpty) {
          mensajes.add({'role': role, 'content': contenido});
          continue;
        }
        final traducido = await _traducirTexto(contenido, plantilla);
        mensajes.add({'role': role, 'content': traducido});
      }
      return FilaDataset(
        instruccion: fila.instruccion.isEmpty
            ? ''
            : await _traducirTexto(fila.instruccion, plantilla),
        entrada: fila.entrada,
        salida: fila.salida,
        idioma: idioma,
        extra: {...fila.extra, 'messages': mensajes},
      );
    }
    final origen = {
      'instruction': fila.instruccion,
      'input': fila.entrada,
      'output': fila.salida,
    };
    final respuesta = await proveedor.completar(
      plantilla.replaceFirst('{json}', jsonEncode(origen)),
    );
    final m = extraerJson(respuesta);
    return FilaDataset(
      instruccion: '${m['instruction'] ?? ''}',
      entrada: '${m['input'] ?? ''}',
      salida: '${m['output'] ?? ''}',
      idioma: idioma,
      extra: fila.extra,
    );
  }

  /// Translates a single piece of text (one message) and returns only the
  /// text, without formatting: it asks for one-key JSON to extract it safely.
  Future<String> _traducirTexto(String texto, String plantilla) async {
    final respuesta = await proveedor.completar(
      plantilla.replaceFirst('{json}', jsonEncode({'texto': texto})),
    );
    try {
      final m = extraerJson(respuesta);
      final t = m['texto'] ?? m['text'] ?? m['output'];
      if (t != null) return '$t';
    } catch (_) {}
    // If the model did not return JSON, use the text as is.
    return respuesta.trim();
  }

  /// Toma N muestras ya traducidas, las vuelve al inglés y mide la
  /// similitud de palabras contra el original.
  Future<ResultadoValidacion> retrotraducir({
    required String rutaEntrada,
    required String rutaSalida,
    int n = 10,
    String idiomaOrigen = 'inglés',
    String idiomaDestino = 'español neutro',
    String codigoOrigen = 'en',
  }) async {
    final originales = await RepositorioDataset.leer(rutaEntrada);
    final traducidas = await RepositorioDataset.leer(rutaSalida);
    final total = n.clamp(0,
        [originales.length, traducidas.length].reduce((a, b) => a < b ? a : b));
    final muestras = <({int indice, double puntaje})>[];
    for (var i = 0; i < total; i++) {
      final vuelta = await _traducirFila(traducidas[i],
          Prompts.traduccionEntre(idiomaDestino, idiomaOrigen), codigoOrigen);
      muestras.add(
          (indice: i, puntaje: similitud(originales[i].salida, vuelta.salida)));
    }
    final media = muestras.isEmpty
        ? 0.0
        : muestras.map((m) => m.puntaje).reduce((a, b) => a + b) /
            muestras.length;
    return ResultadoValidacion(similitudMedia: media, muestras: muestras);
  }

  /// Saca el primer objeto JSON de una respuesta (tolera ```json y texto).
  static Map<String, Object?> extraerJson(String texto) {
    var t = texto.trim();
    t = t.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
    t = t.replaceFirst(RegExp(r'\s*```$'), '');
    final ini = t.indexOf('{');
    final fin = t.lastIndexOf('}');
    if (ini < 0 || fin < ini) {
      throw FormatException(
          'Sin JSON en la respuesta: ${t.substring(0, t.length.clamp(0, 200))}');
    }
    final m = jsonDecode(t.substring(ini, fin + 1));
    if (m is! Map)
      throw const FormatException('La respuesta no es un objeto JSON');
    return m.cast<String, Object?>();
  }

  /// Jaccard de palabras (mismo criterio que el script de referencia).
  static double similitud(String a, String b) {
    final pa = _tokens(a);
    final pb = _tokens(b);
    if (pa.isEmpty || pb.isEmpty) return 0;
    final inter = pa.intersection(pb).length;
    final union = pa.union(pb).length;
    return union == 0 ? 0 : inter / union;
  }

  static Set<String> _tokens(String s) => RegExp(r'[a-z0-9]+')
      .allMatches(s.toLowerCase())
      .map((m) => m.group(0)!)
      .toSet();
}
