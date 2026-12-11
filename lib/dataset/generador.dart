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

  // Plantillas por defecto: la UI las muestra editables; el usuario
  // define su propio parseo. Variables: {premisa} {personaje} {lugar}
  // {largas} {i}.
  static const instruccionDefecto = 'Escribe un cuento corto sobre: {premisa}';
  static const entradaDefecto = 'Personaje: {personaje}. Lugar: {lugar}.';
  static const salidaDefecto =
      '{personaje} llegó a {lugar}. {premisa} Al final, {personaje} entendió que todo cambiaría.';
  static const promptDefecto =
      'Escribe un cuento corto en espanol neutro de {largas} palabras '
      'aproximadamente, sobre esta premisa: "{premisa}".\n'
      'Personaje: {personaje}. Lugar: {lugar}.\n'
      'Responde SOLO con el cuento, sin titulo ni markdown.';

  static String expandir(String tpl,
          {required String premisa,
          required String personaje,
          required String lugar,
          int largas = 150,
          int i = 0}) =>
      tpl
          .replaceAll('{premisa}', premisa)
          .replaceAll('{personaje}', personaje)
          .replaceAll('{lugar}', lugar)
          .replaceAll('{largas}', '$largas')
          .replaceAll('{i}', '$i');

  /// Historias combinatorias (sin modelo): base para el dataset.
  /// Lista vacía = valores de ejemplo de arriba.
  List<FilaDataset> porPlantilla({
    int max = 200,
    List<String> listaPremisas = semillas,
    List<String> listaPersonajes = personajes,
    List<String> listaLugares = lugares,
    String plantillaInstruccion = instruccionDefecto,
    String plantillaEntrada = entradaDefecto,
    String plantillaSalida = salidaDefecto,
  }) {
    final premisas = listaPremisas.isEmpty ? semillas : listaPremisas;
    final pers = listaPersonajes.isEmpty ? personajes : listaPersonajes;
    final lugs = listaLugares.isEmpty ? lugares : listaLugares;
    final out = <FilaDataset>[];
    var i = 0;
    for (final lugar in lugs) {
      for (final personaje in pers) {
        for (final premisa in premisas) {
          if (max > 0 && out.length >= max) return out;
          String x(String tpl) => expandir(tpl,
              premisa: premisa, personaje: personaje, lugar: lugar, i: i);
          out.add(FilaDataset(
            instruccion: x(plantillaInstruccion),
            entrada: x(plantillaEntrada),
            salida: x(plantillaSalida),
            idioma: 'es',
            extra: const {'origen': 'plantilla'},
          ));
          i++;
        }
      }
    }
    return out;
  }

  /// Historias generadas por el modelo, una a la vez.
  /// Lista vacía = valores de ejemplo de arriba.
  Future<List<FilaDataset>> conModelo({
    required int cantidad,
    int largas = 150,
    List<String> listaPremisas = semillas,
    List<String> listaPersonajes = personajes,
    List<String> listaLugares = lugares,
    String plantillaPrompt = promptDefecto,
    String plantillaInstruccion = instruccionDefecto,
    String plantillaEntrada = entradaDefecto,
    void Function(int hechas, int total)? progreso,
    bool Function()? cancelado,
  }) async {
    final p = proveedor;
    if (p == null) throw StateError('Falta configurar el proveedor de modelos');
    final premisas = listaPremisas.isEmpty ? semillas : listaPremisas;
    final pers = listaPersonajes.isEmpty ? personajes : listaPersonajes;
    final lugs = listaLugares.isEmpty ? lugares : listaLugares;
    final out = <FilaDataset>[];
    for (var i = 0; i < cantidad; i++) {
      if (cancelado?.call() ?? false) break;
      final premisa = premisas[i % premisas.length];
      final personaje = pers[i % pers.length];
      final lugar = lugs[i % lugs.length];
      String x(String tpl) => expandir(tpl,
          premisa: premisa,
          personaje: personaje,
          lugar: lugar,
          largas: largas,
          i: i);
      final texto = await p.completar(x(plantillaPrompt), temperatura: 0.8);
      out.add(FilaDataset(
        instruccion: x(plantillaInstruccion),
        entrada: x(plantillaEntrada),
        salida: texto.trim(),
        idioma: 'es',
        extra: const {'origen': 'modelo'},
      ));
      progreso?.call(i + 1, cantidad);
    }
    return out;
  }
}
