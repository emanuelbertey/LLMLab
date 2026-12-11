/// Detector de idioma heurístico (sin dependencias ni modelos).
///
/// Cuenta palabras funcionales típicas de cada idioma: alcanza para
/// validar datasets, no para producción.
class DetectorIdioma {
  DetectorIdioma._();

  static const _pistas = <String, Set<String>>{
    'es': {
      'el', 'la', 'los', 'las', 'de', 'que', 'y', 'en', 'un', 'una', 'por',
      'con', 'para', 'del', 'se', 'su', 'al', 'es', 'como', 'más', 'pero',
      'no', 'lo', 'le', 'ya', 'muy', 'sin', 'sobre', 'también', 'cuando',
    },
    'en': {
      'the', 'a', 'an', 'of', 'to', 'and', 'in', 'is', 'that', 'it', 'for',
      'on', 'with', 'as', 'was', 'at', 'by', 'this', 'be', 'from', 'or',
      'not', 'are', 'but', 'what', 'all', 'when', 'we', 'they', 'you',
    },
    'pt': {
      'o', 'a', 'os', 'as', 'de', 'que', 'e', 'em', 'um', 'uma', 'por',
      'com', 'para', 'do', 'da', 'se', 'sua', 'ao', 'é', 'como', 'mais',
      'mas', 'não', 'eu', 'ele', 'ela', 'muito', 'sem', 'sobre', 'também',
      'quando', 'você',
    },
    'fr': {
      'le', 'la', 'les', 'de', 'des', 'du', 'un', 'une', 'et', 'en', 'que',
      'qui', 'est', 'pour', 'dans', 'par', 'avec', 'au', 'aux', 'ce', 'il',
      'elle', 'pas', 'plus', 'mais', 'ne', 'sur', 'comme', 'quand', 'vous',
    },
    'de': {
      'der', 'die', 'das', 'und', 'ist', 'in', 'den', 'von', 'zu', 'mit',
      'sich', 'des', 'auf', 'für', 'als', 'dem', 'nicht', 'ein', 'eine',
      'auch', 'es', 'an', 'werden', 'aus', 'er', 'hat', 'dass', 'sie',
      'nach', 'bei', 'oder', 'wenn',
    },
  };

  /// Devuelve el código (`es`, `en`, …) o `?` si no hay pistas.
  static String detectar(String texto) {
    final palabras = RegExp(r'\p{L}+', unicode: true)
        .allMatches(texto.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (palabras.isEmpty) return '?';
    var mejor = '?';
    var mejorPuntaje = 0;
    _pistas.forEach((idioma, comunes) {
      var puntaje = 0;
      for (final p in palabras) {
        if (comunes.contains(p)) puntaje++;
      }
      if (puntaje > mejorPuntaje) {
        mejorPuntaje = puntaje;
        mejor = idioma;
      }
    });
    return mejorPuntaje == 0 ? '?' : mejor;
  }
}
