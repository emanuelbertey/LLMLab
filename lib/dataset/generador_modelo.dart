import '../translate/proveedor.dart';
import 'modelo.dart';
import 'plantillas_generacion.dart';

/// Generación con modelo: una llamada por fila, con el prompt del usuario.
class GeneradorModelo {
  final ProveedorChat proveedor;

  const GeneradorModelo(this.proveedor);

  Future<List<FilaDataset>> generar({
    required int cantidad,
    int largas = 150,
    List<String> listaPremisas = premisasEjemplo,
    List<String> listaPersonajes = personajesEjemplo,
    List<String> listaLugares = lugaresEjemplo,
    String plantillaPrompt = promptDefecto,
    String plantillaInstruccion = instruccionDefecto,
    String plantillaEntrada = entradaDefecto,
    void Function(int hechas, int total)? progreso,
    bool Function()? cancelado,
  }) async {
    final premisas = listaONoVacia(listaPremisas, premisasEjemplo);
    final pers = listaONoVacia(listaPersonajes, personajesEjemplo);
    final lugs = listaONoVacia(listaLugares, lugaresEjemplo);
    final out = <FilaDataset>[];
    for (var i = 0; i < cantidad; i++) {
      if (cancelado?.call() ?? false) break;
      final premisa = premisas[i % premisas.length];
      final personaje = pers[i % pers.length];
      final lugar = lugs[i % lugs.length];
      String x(String tpl) => expandirPlantilla(tpl,
          premisa: premisa,
          personaje: personaje,
          lugar: lugar,
          largas: largas,
          i: i);
      final texto = await proveedor.completar(x(plantillaPrompt), temperatura: 0.8);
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
