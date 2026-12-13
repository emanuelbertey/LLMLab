/// Prompts del laboratorio (equivalen a los del script de referencia).
class Prompts {
  Prompts._();

  static const traduccion =
      '''Traduce del ingles al espanol neutro el siguiente JSON.
Reglas: responde SOLO con el JSON traducido, mismas claves, sin
explicaciones ni markdown. Conserva numeros, nombres propios, codigo
y formato. Si un campo esta vacio, dejalo vacio.

{json}''';

  /// Prompt para cualquier par de idiomas (selector Desde/A de Traducir).
  static String traduccionEntre(String origen, String destino) =>
      'Traduce del $origen al $destino el siguiente JSON.\n'
      'Reglas: responde SOLO con el JSON traducido, mismas claves, sin\n'
      'explicaciones ni markdown. Conserva numeros, nombres propios, codigo\n'
      'y formato. Si un campo esta vacio, dejalo vacio.\n\n{json}';

  static const retrotraduccion =
      '''Traduce del espanol al ingles el siguiente JSON.
Reglas: responde SOLO con el JSON traducido, mismas claves, sin
explicaciones ni markdown. Conserva numeros, nombres propios, codigo
y formato. Si un campo esta vacio, dejalo vacio.

{json}''';

  static const historia = '''Escribe un cuento corto en espanol neutro de
{largas} palabras aproximadamente, sobre esta premisa: "{premisa}".
Personajes: {personajes}. Lugar: {lugar}.
Responde SOLO con el cuento, sin titulo ni markdown.''';
}
