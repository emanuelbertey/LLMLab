import 'dart:convert';

import 'modelo.dart';

/// Limpieza de datasets: vacías, duplicadas y contaminación por n-gramas
/// (la misma idea que el script de referencia `traducir_dataset.py`).
class FiltroDataset {
  FiltroDataset._();

  static List<String> _palabras(String texto) => texto
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .split(' ')
      .where((p) => p.isNotEmpty)
      .toList();

  static Set<String> ngramas(String texto, int n) {
    final p = _palabras(texto);
    if (n <= 0 || p.length < n) return {};
    return {
      for (var i = 0; i <= p.length - n; i++) p.sublist(i, i + n).join(' '),
    };
  }

  /// Quita filas vacías y duplicadas exactas.
  static List<FilaDataset> limpiar(List<FilaDataset> filas) {
    final vistos = <String>{};
    final out = <FilaDataset>[];
    for (final f in filas) {
      if (f.vacia) continue;
      if (!vistos.add(f.texto)) continue;
      out.add(f);
    }
    return out;
  }

  /// Quita las filas que comparten algún n-grama con el corpus de
  /// referencia (test sets, benchmarks, Wikipedia…).
  static ({List<FilaDataset> limpias, int quitadas}) contaminacion(
    List<FilaDataset> filas,
    List<String> corpus, {
    int n = 8,
  }) {
    final prohibidos = <String>{};
    for (final c in corpus) {
      final texto = _textoDeLinea(c);
      prohibidos.addAll(ngramas(texto, n));
    }
    final limpias = <FilaDataset>[];
    for (final f in filas) {
      if (ngramas(f.texto, n).intersection(prohibidos).isEmpty) {
        limpias.add(f);
      }
    }
    return (limpias: limpias, quitadas: filas.length - limpias.length);
  }

  static String _textoDeLinea(String linea) {
    try {
      final m = jsonDecode(linea);
      if (m is Map) {
        return FilaDataset.fromJson(m.cast<String, Object?>()).texto;
      }
    } catch (_) {}
    return linea;
  }

  /// Resumen para mostrar en la UI.
  static Map<String, Object> estadisticas(List<FilaDataset> filas) {
    final largos = filas.map((f) => f.texto.length).toList()..sort();
    final repetidas = filas.length - filas.map((f) => f.texto).toSet().length;
    final vacias = filas.where((f) => f.vacia).length;
    return {
      'total': filas.length,
      'vacias': vacias,
      'repetidas': repetidas,
      'largo_min': largos.isEmpty ? 0 : largos.first,
      'largo_max': largos.isEmpty ? 0 : largos.last,
      'largo_mediana': largos.isEmpty ? 0 : largos[largos.length ~/ 2],
    };
  }
}
