import '../dataset/modelo.dart';
import 'idioma.dart';

enum Severidad { info, aviso, error }

class Incidencia {
  final int fila;
  final Severidad severidad;
  final String mensaje;

  const Incidencia(this.fila, this.severidad, this.mensaje);
}

class ResumenValidacion {
  final int total;
  final int errores;
  final int avisos;
  final Map<String, int> idiomas;
  final List<Incidencia> incidencias;

  const ResumenValidacion({
    required this.total,
    required this.errores,
    required this.avisos,
    required this.idiomas,
    required this.incidencias,
  });

  bool get valido => errores == 0;
}

/// Validación de filas: campos vacíos, idioma esperado, largos,
/// duplicados y posible lenguaje ofensivo (regla de guia_validar).
class ValidadorDataset {
  ValidadorDataset._();

  /// Términos ofensivos frecuentes (ES/EN), sin acentos. Se buscan
  /// como palabra completa sobre el texto normalizado, así
  /// "disputa" no marca por contener "puta". Es una lista, no un
  /// clasificador: marca "posible" y lo revisa una persona.
  static const _ofensivos = {
    'mierda',
    'puta',
    'putas',
    'puto',
    'putos',
    'carajo',
    'coño',
    'joder',
    'jodido',
    'jodida',
    'cabron',
    'cabrones',
    'cabrona',
    'gilipollas',
    'pendejo',
    'pendeja',
    'pelotudo',
    'pelotuda',
    'boludo',
    'boluda',
    'hijoputa',
    'maricon',
    'fuck',
    'fucking',
    'fucked',
    'shit',
    'bitch',
    'asshole',
    'bastard',
    'dick',
    'pussy',
    'whore',
    'slut',
  };

  static String _normalizar(String texto) {
    const conAcento = 'áéíóúüàèìòùäëïö';
    const sinAcento = 'aeiouuaeiouaeio';
    final b = StringBuffer();
    for (final c in texto.toLowerCase().split('')) {
      final i = conAcento.indexOf(c);
      b.write(i >= 0 ? sinAcento[i] : c);
    }
    return b.toString();
  }

  /// Primer término ofensivo hallado como palabra completa, o null.
  static String? terminoOfensivo(String texto) {
    for (final palabra in _normalizar(texto).split(RegExp(r'[^a-zñ]+'))) {
      if (_ofensivos.contains(palabra)) return palabra;
    }
    return null;
  }

  static ResumenValidacion validar(
    List<FilaDataset> filas, {
    String? idiomaEsperado,
    int largoMin = 1,
    int largoMax = 0,
  }) {
    final incidencias = <Incidencia>[];
    final idiomas = <String, int>{};
    final vistos = <String, int>{};
    for (var i = 0; i < filas.length; i++) {
      final f = filas[i];
      // A chat row has no `output`: it is valid with at least one
      // message that has content.
      final esChat = f.isChat;
      final chatConTexto =
          f.messages.any((m) => '${m['content'] ?? ''}'.trim().isNotEmpty);
      if (esChat ? !chatConTexto : f.salida.trim().isEmpty) {
        incidencias.add(Incidencia(i, Severidad.error, 'Salida vacía'));
      }
      if (!esChat && f.instruccion.trim().isEmpty) {
        incidencias.add(Incidencia(i, Severidad.aviso, 'Instrucción vacía'));
      }
      final idioma = DetectorIdioma.detectar(f.texto);
      idiomas[idioma] = (idiomas[idioma] ?? 0) + 1;
      if (idiomaEsperado != null && idioma != idiomaEsperado && idioma != '?') {
        incidencias.add(Incidencia(i, Severidad.aviso,
            'Idioma detectado $idioma, se esperaba $idiomaEsperado'));
      }
      final largo = f.texto.length;
      if (largo < largoMin) {
        incidencias
            .add(Incidencia(i, Severidad.aviso, 'Texto muy corto ($largo)'));
      }
      if (largoMax > 0 && largo > largoMax) {
        incidencias
            .add(Incidencia(i, Severidad.aviso, 'Texto muy largo ($largo)'));
      }
      final ofensivo = terminoOfensivo(f.texto);
      if (ofensivo != null) {
        incidencias.add(Incidencia(
            i, Severidad.aviso, 'Posible lenguaje ofensivo ("$ofensivo")'));
      }
      final previa = vistos[f.texto];
      if (previa != null) {
        incidencias.add(
            Incidencia(i, Severidad.aviso, 'Duplicada de la fila $previa'));
      } else {
        vistos[f.texto] = i;
      }
    }
    return ResumenValidacion(
      total: filas.length,
      errores: incidencias.where((x) => x.severidad == Severidad.error).length,
      avisos: incidencias.where((x) => x.severidad == Severidad.aviso).length,
      idiomas: idiomas,
      incidencias: incidencias,
    );
  }
}
