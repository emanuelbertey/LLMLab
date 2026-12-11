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
  }) async {
    var filas = await RepositorioDataset.leer(rutaEntrada);
    if (limite > 0) filas = filas.take(limite).toList();
    final hechas = await RepositorioDataset.contar(rutaSalida);
    if (hechas >= filas.length) return 0;

    var nuevas = 0;
    for (var i = hechas; i < filas.length; i++) {
      if (cancelado?.call() ?? false) break;
      final trad = await _traducirFila(filas[i], Prompts.traduccion, 'es');
      await RepositorioDataset.agregar(rutaSalida, [trad]);
      nuevas++;
      progreso?.call(
          ProgresoTraduccion(hechas: i + 1, total: filas.length));
    }
    return nuevas;
  }

  Future<FilaDataset> _traducirFila(
    FilaDataset fila,
    String plantilla,
    String idioma,
  ) async {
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

  /// Toma N muestras ya traducidas, las vuelve al inglés y mide la
  /// similitud de palabras contra el original.
  Future<ResultadoValidacion> retrotraducir({
    required String rutaEntrada,
    required String rutaSalida,
    int n = 10,
  }) async {
    final originales = await RepositorioDataset.leer(rutaEntrada);
    final traducidas = await RepositorioDataset.leer(rutaSalida);
    final total = n.clamp(0, [originales.length, traducidas.length].reduce((a, b) => a < b ? a : b));
    final muestras = <({int indice, double puntaje})>[];
    for (var i = 0; i < total; i++) {
      final vuelta =
          await _traducirFila(traducidas[i], Prompts.retrotraduccion, 'en');
      muestras.add((indice: i, puntaje: similitud(originales[i].salida, vuelta.salida)));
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
      throw FormatException('Sin JSON en la respuesta: ${t.substring(0, t.length.clamp(0, 200))}');
    }
    final m = jsonDecode(t.substring(ini, fin + 1));
    if (m is! Map) throw const FormatException('La respuesta no es un objeto JSON');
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
