import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/dataset/generador.dart';
import 'package:lmmlab/translate/proveedor.dart';

/// Proveedor mock: registra cada pedido y responde eco identificable.
class _Mock implements ProveedorChat {
  final pedidos = <String>[];

  @override
  Future<String> completar(String prompt, {double temperatura = 0.2}) async {
    pedidos.add(prompt);
    return 'respuesta ${pedidos.length}';
  }

  @override
  Future<String> conversar(List<Map<String, Object?>> mensajes,
          {double temperatura = 0.8}) async =>
      'respuesta';

  @override
  void cerrar() {}
}

void main() {
  test('el pedido sale de la misma instrucción+entrada que guarda la fila',
      () async {
    final mock = _Mock();
    final noticias =
        ejemplosGeneracion.firstWhere((e) => e.id == 'noticias');
    final filas = await GeneradorHistorias(proveedor: mock).conModelo(
      cantidad: 2,
      listaPremisas: noticias.premisas,
      listaPersonajes: noticias.personajes,
      listaLugares: noticias.lugares,
      plantillaInstruccion: noticias.instruccion,
      plantillaEntrada: noticias.entrada,
    );
    expect(filas, hasLength(2));
    for (var i = 0; i < filas.length; i++) {
      // La fila dice noticia y el pedido también: misma premisa,
      // mismo personaje, mismo lugar. Nada de cuento de Mara.
      expect(filas[i].instruccion, contains('noticia breve'));
      expect(mock.pedidos[i], contains(filas[i].instruccion));
      expect(mock.pedidos[i], contains(filas[i].entrada));
      expect(mock.pedidos[i], contains(noticias.premisas[i]));
      expect(mock.pedidos[i], isNot(contains('cuento')));
      expect(mock.pedidos[i], isNot(contains('{premisa}')));
      expect(filas[i].salida, 'respuesta ${i + 1}');
    }
  });

  test('cada ejemplo genera pedidos coherentes con su instrucción', () async {
    for (final e in ejemplosGeneracion) {
      final mock = _Mock();
      final filas = await GeneradorHistorias(proveedor: mock).conModelo(
        cantidad: 1,
        listaPremisas: e.premisas,
        listaPersonajes: e.personajes,
        listaLugares: e.lugares,
        plantillaInstruccion: e.instruccion,
        plantillaEntrada: e.entrada,
      );
      expect(mock.pedidos.single, contains(filas.single.instruccion),
          reason: e.id);
      expect(mock.pedidos.single, contains(e.premisas.first), reason: e.id);
    }
  });

  test('pedidoAlModelo sin entrada no inventa contexto', () {
    final p = pedidoAlModelo(instruccion: '¿Qué es un volcán?');
    expect(p, contains('Instrucción: ¿Qué es un volcán?'));
    expect(p, isNot(contains('Entrada:')));
  });
}
