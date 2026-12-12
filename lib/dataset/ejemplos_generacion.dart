/// Presets especializados para la pestaña Ejemplos del Generador.
/// Cada uno carga listas + plantillas + prompt en la pestaña Crear.
class EjemploGeneracion {
  final String id;
  final String nombre;
  final String descripcion;
  final List<String> premisas;
  final List<String> personajes;
  final List<String> lugares;
  final String instruccion;
  final String entrada;
  final String salida;
  final String prompt;

  const EjemploGeneracion({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.premisas,
    required this.personajes,
    required this.lugares,
    required this.instruccion,
    required this.entrada,
    required this.salida,
    required this.prompt,
  });
}

const ejemplosGeneracion = <EjemploGeneracion>[
  EjemploGeneracion(
    id: 'cuentos',
    nombre: 'Cuentos cortos',
    descripcion: 'Historia breve con personaje, lugar y una premisa.',
    premisas: [
      'Encontró una carta que no debía leer.',
      'Perdió su sombra al cruzar el puente.',
      'Un perro lo siguió durante tres días.',
      'La lluvia no paró nunca.',
    ],
    personajes: ['Mara', 'el viejo Tobías', 'Nina', 'el farero'],
    lugares: [
      'un pueblo junto al mar',
      'una estación abandonada',
      'el Mercado Viejo',
      'un bosque de niebla',
    ],
    instruccion: 'Escribe un cuento corto sobre: {premisa}',
    entrada: 'Personaje: {personaje}. Lugar: {lugar}.',
    salida:
        '{personaje} llegó a {lugar}. {premisa} Al final, {personaje} entendió que todo cambiaría.',
    prompt:
        'Escribe un cuento corto en espanol neutro de {largas} palabras '
        'aproximadamente, sobre esta premisa: "{premisa}".\n'
        'Personaje: {personaje}. Lugar: {lugar}.\n'
        'Responde SOLO con el cuento, sin titulo ni markdown.',
  ),
  EjemploGeneracion(
    id: 'fabulas',
    nombre: 'Fábulas con moraleja',
    descripcion: 'Animales que hablan y una moraleja al final.',
    premisas: [
      'La zorra despreció las uvas que no pudo alcanzar.',
      'El león perdonó al ratón que lo despertó.',
      'La liebre se burló de la tortuga lenta.',
      'El cuervo soltó la piedra y salvó al pueblo.',
    ],
    personajes: ['la zorra', 'el león', 'la tortuga', 'el cuervo'],
    lugares: ['el bosque', 'la sabana', 'el camino del campo', 'la plaza del pueblo'],
    instruccion: 'Escribe una fábula breve sobre: {premisa}',
    entrada: 'Protagonista: {personaje}. Escenario: {lugar}.',
    salida:
        'En {lugar}, {personaje} vivió esto: {premisa} Y aprendió su lección.',
    prompt:
        'Escribe una fábula breve en espanol neutro, con diálogo si aplica '
        'y una moraleja final de una línea. Premisa: "{premisa}". '
        'Protagonista: {personaje}. Escenario: {lugar}.',
  ),
  EjemploGeneracion(
    id: 'noticias',
    nombre: 'Noticias breves',
    descripcion: 'Titular y cuerpo de noticia, estilo diario local.',
    premisas: [
      'Inauguraron la biblioteca del barrio',
      'El ferry volvió a navegar tras la tormenta',
      'El mercado central estrenó puestos nuevos',
      'El equipo local ganó el torneo regional',
    ],
    personajes: ['el intendente', 'la vecina Marta', 'el capitán del ferry', 'el DT local'],
    lugares: ['puerto Esperanza', 'el centro de la ciudad', 'el barrio Norte'],
    instruccion: 'Escribe una noticia breve sobre: {premisa}',
    entrada: 'Fuente: {personaje}. Lugar: {lugar}.',
    salida:
        'Titular: {premisa}. En {lugar}, {personaje} contó los detalles a la prensa local.',
    prompt:
        'Escribe una noticia breve de diario en espanol neutro: titular en '
        'mayúsculas y dos párrafos. Tema: "{premisa}". Fuente: {personaje}. Lugar: {lugar}.',
  ),
  EjemploGeneracion(
    id: 'preguntas',
    nombre: 'Preguntas y respuestas',
    descripcion: 'Pregunta clara y respuesta explicada, para datasets de instrucción.',
    premisas: [
      '¿Cómo funciona la fotosíntesis?',
      '¿Por qué el cielo es azul?',
      '¿Cómo se hace una masa de pizza casera?',
      '¿Qué es un volcán y cómo entra en erupción?',
    ],
    personajes: ['un estudiante', 'una profesora', 'un cocinero', 'una geóloga'],
    lugares: ['en clase', 'en la cocina', 'en el laboratorio'],
    instruccion: '{premisa}',
    entrada: 'Contexto: {lugar}. Quien pregunta: {personaje}.',
    salida:
        '{personaje} explica en {lugar}, con pasos simples, la respuesta a: {premisa}',
    prompt:
        'Respondé esta pregunta en espanol neutro, claro y breve (máximo '
        '{largas} palabras), como si fueras {personaje} en {lugar}:\n'
        '{premisa}\n'
        'Respondé SOLO con la respuesta, sin repetir la pregunta.',
  ),
];
