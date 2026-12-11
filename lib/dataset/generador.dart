import '../dataset/modelo.dart';
import '../translate/proveedor.dart';

/// Genera datos sintéticos (cuentos/historias) por plantillas y, si hay
/// proveedor, con un modelo.
class GeneradorHistorias {
  final ProveedorChat? proveedor;

  GeneradorHistorias({this.proveedor});

  static const personajes = [
    'Mara',
    'el viejo Tobías',
    'Nina',
    'el farero',
    'Sito',
  ];
  static const lugares = [
    'un pueblo junto al mar',
    'una estación abandonada',
    'el Mercado Viejo',
    'un bosque de niebla',
    'la azotea de un edificio gris',
  ];
  static const semillas = [
    'Encontró una carta que no debía leer.',
    'Perdió su sombra al cruzar el puente.',
    'Un perro lo siguió durante tres días.',
    'La lluvia no paró nunca.',
    'Le devolvieron un objeto que nunca perdió.',
  ];

  /// Historias combinatorias (sin modelo): base para el dataset.
  List<FilaDataset> porPlantilla({int max = 200}) {
    final out = <FilaDataset>[];
    for (final lugar in lugares) {
      for (final personaje in personajes) {
        for (final semilla in semillas) {
          if (max > 0 && out.length >= max) return out;
          out.add(FilaDataset(
            instruccion: 'Escribe un cuento corto sobre: $semilla',
            entrada: 'Personaje: $personaje. Lugar: $lugar.',
            salida: '$personaje llegó a $lugar. $semilla '
                'Al final, $personaje entendió que todo cambiaría.',
            idioma: 'es',
            extra: const {'origen': 'plantilla'},
          ));
        }
      }
    }
    return out;
  }

  /// Historias generadas por el modelo, una a la vez.
  Future<List<FilaDataset>> conModelo({
    required int cantidad,
    int largas = 150,
    void Function(int hechas, int total)? progreso,
    bool Function()? cancelado,
  }) async {
    final p = proveedor;
    if (p == null) throw StateError('Falta configurar el proveedor de modelos');
    final out = <FilaDataset>[];
    for (var i = 0; i < cantidad; i++) {
      if (cancelado?.call() ?? false) break;
      final premisa = semillas[i % semillas.length];
      final personaje = personajes[i % personajes.length];
      final lugar = lugares[i % lugares.length];
      final prompt = '''
Escribe un cuento corto en espanol neutro de $largas palabras
aproximadamente, sobre esta premisa: "$premisa".
Personaje: $personaje. Lugar: $lugar.
Responde SOLO con el cuento, sin titulo ni markdown.''';
      final texto = await p.completar(prompt, temperatura: 0.8);
      out.add(FilaDataset(
        instruccion: 'Escribe un cuento corto sobre: $premisa',
        entrada: 'Personaje: $personaje. Lugar: $lugar.',
        salida: texto.trim(),
        idioma: 'es',
        extra: const {'origen': 'modelo'},
      ));
      progreso?.call(i + 1, cantidad);
    }
    return out;
  }
}
