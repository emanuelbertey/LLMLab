import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lmmlab/dataset/filtro.dart';
import 'package:lmmlab/dataset/generador.dart';
import 'package:lmmlab/dataset/modelo.dart';
import 'package:lmmlab/dataset/parseo_flujo.dart';
import 'package:lmmlab/dataset/rangos_hf.dart';
import 'package:lmmlab/dataset/repositorio.dart';
import 'package:lmmlab/services/clave_sesion.dart';
import 'package:lmmlab/translate/traductor_dataset.dart';
import 'package:lmmlab/validate/idioma.dart';
import 'package:lmmlab/validate/validador.dart';

void main() {
  test('normaliza Alpaca y Dolly al formato común', () {
    final alpaca = FilaDataset.fromJson({
      'instruction': 'Suma',
      'input': '2+2',
      'output': '4',
    });
    expect(alpaca.instruccion, 'Suma');
    expect(alpaca.entrada, '2+2');
    expect(alpaca.salida, '4');

    final dolly = FilaDataset.fromJson({
      'instruction': 'Resume',
      'context': 'Un texto',
      'response': 'Un resumen',
    });
    expect(dolly.entrada, 'Un texto');
    expect(dolly.salida, 'Un resumen');
  });

  test('quita vacías y duplicadas', () {
    const a = FilaDataset(instruccion: 'x', salida: 'hola');
    const b = FilaDataset(instruccion: 'x', salida: 'hola');
    const vacia = FilaDataset(instruccion: '', salida: '');
    final out = FiltroDataset.limpiar([a, b, vacia]);
    expect(out.length, 1);
  });

  test('filtra contaminación por n-gramas', () {
    final filas = [
      const FilaDataset(instruccion: 'q', salida: 'el gato duerme en la casa'),
      const FilaDataset(
          instruccion: 'q', salida: 'un perro corre por el campo'),
    ];
    final r = FiltroDataset.contaminacion(
      filas,
      ['el gato duerme en la casa'],
      n: 4,
    );
    expect(r.quitadas, 1);
    expect(r.limpias.single.salida, contains('perro'));
  });

  test('extrae JSON aunque venga con markdown', () {
    final m = TraductorDataset.extraerJson(
        '```json\n{"instruction":"a","input":"","output":"b"}\n```');
    expect(m['output'], 'b');
  });

  test('similitud Jaccard de palabras', () {
    expect(TraductorDataset.similitud('hola mundo', 'hola mundo'), 1);
    expect(TraductorDataset.similitud('hola', 'adios'), 0);
  });

  test('generador por plantilla respeta el máximo', () {
    final filas = GeneradorHistorias().porPlantilla(max: 7);
    expect(filas.length, 7);
    expect(filas.every((f) => f.salida.isNotEmpty), isTrue);
    expect(filas.every((f) => f.idioma == 'es'), isTrue);
  });

  test('validador detecta salida vacía, idioma y duplicadas', () {
    final filas = [
      const FilaDataset(instruccion: 'q', salida: 'El gato duerme en la casa.'),
      const FilaDataset(instruccion: 'q', salida: 'El gato duerme en la casa.'),
      const FilaDataset(instruccion: 'q', salida: ''),
      const FilaDataset(
          instruccion: 'q', salida: 'The dog runs through the field quickly.'),
    ];
    final r = ValidadorDataset.validar(filas, idiomaEsperado: 'es');
    expect(r.total, 4);
    expect(r.errores, 1); // la salida vacía
    expect(r.avisos, greaterThanOrEqualTo(2)); // duplicada + idioma en
  });

  test('validador marca posible lenguaje ofensivo, palabra completa', () {
    final filas = [
      const FilaDataset(instruccion: 'q', salida: 'El gato duerme en la casa.'),
      const FilaDataset(instruccion: 'q', salida: 'Eso es una mierda, cabrón.'),
      // "disputa" contiene "puta" pero no es la palabra: no marca.
      const FilaDataset(
          instruccion: 'q', salida: 'La disputa se resolvió en la casa.'),
      const FilaDataset(instruccion: 'q', salida: 'What the fuck is this.'),
    ];
    final r = ValidadorDataset.validar(filas, idiomaEsperado: 'es');
    final ofensivas = r.incidencias
        .where((i) => i.mensaje.startsWith('Posible lenguaje ofensivo'))
        .map((i) => i.fila)
        .toList();
    expect(ofensivas, [1, 3]);
    expect(ValidadorDataset.terminoOfensivo('sin nada raro'), isNull);
  });

  test('validador mide contaminación contra datos de prueba', () {
    final filas = [
      const FilaDataset(instruccion: 'q', salida: 'El gato duerme en la casa.'),
      const FilaDataset(
          instruccion: 'q', salida: 'El perro corre en el campo.'),
    ];
    // Sin datos de prueba no se mide: null, no 0%.
    expect(ValidadorDataset.validar(filas).contaminadas, isNull);
    // La misma fila con mayúsculas/acentos distintos coincide igual.
    final prueba = [
      const FilaDataset(instruccion: 'Q', salida: 'EL GATO DUERME EN LA CASA.'),
      const FilaDataset(instruccion: 'q', salida: 'Otra cosa distinta.'),
    ];
    final r = ValidadorDataset.validar(filas, datosPrueba: prueba);
    expect(r.contaminadas, [0]);
    expect(r.totalPrueba, 2);
    expect(
        r.incidencias
            .where((i) => i.mensaje.startsWith('Contaminación'))
            .map((i) => i.fila),
        [0]);
  });

  test('detector de idioma', () {
    expect(DetectorIdioma.detectar('El gato duerme en la casa de mi abuela'),
        'es');
    expect(DetectorIdioma.detectar('The cat is sleeping in the house'), 'en');
    expect(DetectorIdioma.detectar(''), '?');
  });

  test('lee TXT por bloques con título', () async {
    final dir = Directory.systemTemp.createTempSync('lmmlab_txt_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/wiki.txt')
      ..writeAsStringSync('--- Andorra ---\nTexto de Andorra.\n\n'
          '--- Bogotá ---\nTexto de Bogotá.\n');
    final filas = await RepositorioDataset.leer(f.path);
    expect(filas.length, 2);
    expect(filas[0].instruccion, 'Andorra');
    expect(filas[0].salida, 'Texto de Andorra.');
    expect(filas[1].instruccion, 'Bogotá');
  });

  test('bytes de fila wiki con título', () {
    final fila = <String, Object?>{'title': 'A', 'text': 'hola'};
    expect(ServicioRangosHf.bytesDeFila(fila),
        utf8.encode('--- A ---\nhola\n\n').length);
    expect(ServicioRangosHf.filaDe(fila).salida, 'hola');
    expect(ServicioRangosHf.filaDe(fila).instruccion, 'A');
  });

  test('parseo flujo: entrada JSON + flujo JSON', () {
    final vars =
        ParseoFlujo.parsearEntrada('{"premisa": "hola", "personaje": "Mara"}');
    expect(ParseoFlujo.expandir('Hola {personaje}', vars), 'Hola Mara');
    final fila = ParseoFlujo.desdeFlujo(vars,
        '{"instruction": "Sobre {premisa}", "output": "borrador", "extra": 7}');
    expect(fila.instruccion, 'Sobre hola');
    expect(fila.salida, 'borrador');
    expect(fila.extra['extra'], 7);
    final conModelo = ParseoFlujo.desdeFlujo(
        vars, '{"instruction": "I", "output": "borrador"}',
        salida: 'del modelo');
    expect(conModelo.salida, 'del modelo');
    expect(() => ParseoFlujo.parsearEntrada('[1,2]'),
        throwsA(isA<FormatException>()));
  });

  test('traerFilas pagina offset/length y corta en hasta', () async {
    final pedidos = <String>[];
    final svc = ServicioRangosHf(client: MockClient((req) async {
      pedidos.add('${req.url.queryParameters['offset']}'
          '/${req.url.queryParameters['length']}'
          '/${req.url.queryParameters['split']}');
      final offset = int.parse(req.url.queryParameters['offset']!);
      final length = int.parse(req.url.queryParameters['length']!);
      // Dataset de 250 filas: la última página viene corta.
      final n = (250 - offset).clamp(0, length);
      return http.Response(
          jsonEncode({
            'rows': [
              for (var i = 0; i < n; i++)
                {
                  'row': {'title': 'T${offset + i}', 'text': 'texto'}
                },
            ],
          }),
          200);
    }));
    final r = await svc.traerFilas(
        dataset: 'x/y', split: 'test', desde: 100, hasta: 1000);
    expect(pedidos, ['100/100/test', '200/100/test']);
    expect(r.filas.length, 150);
    expect(r.filas.first.instruccion, 'T100');
    expect(r.agotado, isTrue);
    await expectLater(svc.traerFilas(dataset: 'x/y', desde: 5, hasta: 5),
        throwsArgumentError);
  });

  test('tamaño HF: elige split y formatea filas/bytes', () async {
    final svc = ServicioRangosHf(client: MockClient((req) async {
      expect(req.url.path, '/size');
      return http.Response(
          jsonEncode({
            'size': {
              'splits': [
                {
                  'config': 'default',
                  'split': 'train',
                  'num_rows': 1841155,
                  'num_bytes_parquet_files': 3493595869,
                },
                {
                  'config': 'default',
                  'split': 'test',
                  'num_rows': 6224733,
                  'num_bytes_parquet_files': 546041925,
                },
              ],
            },
          }),
          200);
    }));
    final t = await svc.traerTamano(dataset: 'x/y', split: 'test');
    expect(t!.filas, 6224733);
    expect(TamanoDataset.formatearFilas(1841155), '1.841.155');
    expect(TamanoDataset.formatearBytes(3493595869), '3,5 GB');
    expect(TamanoDataset.formatearBytes(98200000), '98,2 MB');
    expect(TamanoDataset.desdeJson({'size': {}}), isNull);
  });

  test('la pass de sesión vive en memoria y se puede olvidar', () {
    ClaveSesion.poner('  secreta  ');
    expect(ClaveSesion.clave, 'secreta');
    expect(ClaveSesion.hay, isTrue);
    ClaveSesion.olvidar();
    expect(ClaveSesion.hay, isFalse);
  });
}
