import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lmmlab/kaggle/kaggle_service.dart';

/// Mock de Kaggle+GCS: kaggle.com responde 302 a GCS firmado; GCS
/// responde 206 con Content-Range si viene Range, o 200 entero si
/// [ignoraRange]. Registra qué headers llegaron a cada host.
class MockKaggle {
  MockKaggle(this.datos, {this.ignoraRange = false, this.fallaVeces = 0});

  final Uint8List datos;
  final bool ignoraRange;
  int fallaVeces;
  final List<Map<String, String>> headersKaggle = [];
  final List<Map<String, String>> headersGcs = [];

  http.Client get client => MockClient((req) async {
        if (req.url.host == 'www.kaggle.com') {
          headersKaggle.add(req.headers);
          return http.Response('', 302, headers: {
            'location': 'https://storage.googleapis.com/firmado/archivo',
          });
        }
        headersGcs.add(req.headers);
        if (fallaVeces > 0) {
          fallaVeces--;
          return http.Response('error', 500);
        }
        final range = req.headers['Range'] ?? req.headers['range'];
        if (!ignoraRange && range != null) {
          final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
          final desde = int.parse(m.group(1)!);
          final hasta = int.parse(m.group(2)!);
          final fin = hasta + 1 > datos.length ? datos.length : hasta + 1;
          return http.Response.bytes(
            Uint8List.sublistView(datos, desde, fin),
            206,
            headers: {
              'content-range': 'bytes $desde-${fin - 1}/${datos.length}',
            },
          );
        }
        return http.Response.bytes(datos, 200);
      });
}

void main() {
  final datos = Uint8List.fromList(List.generate(100, (i) => i));
  const cuenta = KaggleCuenta(user: 'eldrom', key: 'KGAT_prueba');

  test('302 a GCS sin Authorization y Range sobrevive (206)', () async {
    final mock = MockKaggle(datos);
    final k = KaggleService(client: mock.client);
    final trozo = await k.leerRangoDataset(
        cuenta: cuenta,
        datasetSlug: 'ds',
        archivo: 'a.bin',
        inicio: 10,
        largo: 5);
    expect(trozo, [10, 11, 12, 13, 14]);
    expect(mock.headersKaggle.single['Authorization'], 'Bearer KGAT_prueba');
    expect(mock.headersGcs.single.containsKey('Authorization'), isFalse);
    expect(mock.headersGcs.single['Range'], 'bytes=10-14');
  });

  test('total con bytes=0-0 desde Content-Range', () async {
    final k = KaggleService(client: MockKaggle(datos).client);
    final total = await k.totalArchivoDataset(
        cuenta: cuenta, datasetSlug: 'ds', archivo: 'a.bin');
    expect(total, 100);
  });

  test('fallback 200 recorta en RAM', () async {
    final k =
        KaggleService(client: MockKaggle(datos, ignoraRange: true).client);
    final trozo = await k.leerRangoDataset(
        cuenta: cuenta,
        datasetSlug: 'ds',
        archivo: 'a.bin',
        inicio: 90,
        largo: 10);
    expect(trozo, List.generate(10, (i) => 90 + i));
    expect(
        await k.totalArchivoDataset(
            cuenta: cuenta, datasetSlug: 'ds', archivo: 'a.bin'),
        100);
  });

  test('descarga por bloques con progreso y reintento de bloque',
      () async {
    final dir = await Directory.systemTemp.createTemp('kaggle_rangos');
    addTearDown(() => dir.delete(recursive: true));
    final destino = File('${dir.path}/a.bin');
    // Primer bloque falla una vez en GCS: debe reintentar y seguir.
    final mock = MockKaggle(datos, fallaVeces: 1);
    final k = KaggleService(client: mock.client);
    final progresos = <int>[];
    final bajados = await k.descargarRangoDataset(
      cuenta: cuenta,
      datasetSlug: 'ds',
      archivo: 'a.bin',
      destino: destino,
      desde: 10,
      hasta: 60,
      bloque: 20,
      onProgreso: (b, t) => progresos.add(b),
    );
    expect(bajados, 50);
    expect(await destino.readAsBytes(), datos.sublist(10, 60));
    expect(progresos.last, 50);
  });

  test('reanuda desde parcial existente', () async {
    final dir = await Directory.systemTemp.createTemp('kaggle_rangos');
    addTearDown(() => dir.delete(recursive: true));
    final destino = File('${dir.path}/a.bin');
    await destino.writeAsBytes(datos.sublist(0, 30));
    final k = KaggleService(client: MockKaggle(datos).client);
    final bajados = await k.descargarRangoDataset(
      cuenta: cuenta,
      datasetSlug: 'ds',
      archivo: 'a.bin',
      destino: destino,
      bloque: 20,
    );
    expect(bajados, 70);
    expect(await destino.readAsBytes(), datos);
  });
}
