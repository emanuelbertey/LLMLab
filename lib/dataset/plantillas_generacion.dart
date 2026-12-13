/// Plantillas y listas de ejemplo para generación sintética.
/// La pantalla las muestra editables: el usuario define su parseo.
/// Variables disponibles: {premisa} {personaje} {lugar} {largas} {i}.

const premisasEjemplo = [
  'Encontró una carta que no debía leer.',
  'Perdió su sombra al cruzar el puente.',
  'Un perro lo siguió durante tres días.',
  'La lluvia no paró nunca.',
  'Le devolvieron un objeto que nunca perdió.',
];

const personajesEjemplo = [
  'Mara',
  'el viejo Tobías',
  'Nina',
  'el farero',
  'Sito',
];

const lugaresEjemplo = [
  'un pueblo junto al mar',
  'una estación abandonada',
  'el Mercado Viejo',
  'un bosque de niebla',
  'la azotea de un edificio gris',
];

const instruccionDefecto = 'Escribe un cuento corto sobre: {premisa}';
const entradaDefecto = 'Personaje: {personaje}. Lugar: {lugar}.';
const salidaDefecto =
    '{personaje} llegó a {lugar}. {premisa} Al final, {personaje} entendió que todo cambiaría.';

/// Expande una plantilla con las variables de la fila en curso.
String expandirPlantilla(String tpl,
    {required String premisa,
    required String personaje,
    required String lugar,
    int largas = 150,
    int i = 0}) {
  return tpl
      .replaceAll('{premisa}', premisa)
      .replaceAll('{personaje}', personaje)
      .replaceAll('{lugar}', lugar)
      .replaceAll('{largas}', '$largas')
      .replaceAll('{i}', '$i');
}

/// Lista del usuario, o la de ejemplo si la dejó vacía.
List<String> listaONoVacia(List<String> lista, List<String> defecto) =>
    lista.isEmpty ? defecto : lista;

/// Pedido exacto que se manda al modelo, derivado de la MISMA
/// instrucción+entrada que quedan guardadas en la fila: una sola
/// fuente de verdad, sin prompt separado que pueda contradecirla.
String pedidoAlModelo({
  required String instruccion,
  String entrada = '',
  int largas = 150,
}) {
  final e = entrada.trim();
  return 'Cumplí esta instrucción y respondé SOLO con la salida, '
      'sin título ni markdown, en español neutro, unas $largas '
      'palabras como máximo.\n'
      'Instrucción: ${instruccion.trim()}'
      '${e.isEmpty ? '' : '\nEntrada: $e'}';
}
