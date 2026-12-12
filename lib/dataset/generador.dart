import '../translate/proveedor.dart';
import 'generador_modelo.dart';
import 'generador_plantilla.dart';
import 'modelo.dart';
import 'plantillas_generacion.dart' as pl;

export 'ejemplos_generacion.dart';
export 'generador_modelo.dart';
export 'generador_plantilla.dart';
export 'plantillas_generacion.dart';

/// Fachada histórica: delega en [GeneradorPlantilla] (sin modelo) y
/// en [GeneradorModelo] (con API). Las listas y plantillas viven en
/// `plantillas_generacion.dart`.
class GeneradorHistorias {
  final ProveedorChat? proveedor;

  GeneradorHistorias({this.proveedor});

  static const premisas = pl.premisasEjemplo;
  static const personajes = pl.personajesEjemplo;
  static const lugares = pl.lugaresEjemplo;
  static const semillas = pl.premisasEjemplo;
  static const instruccionDefecto = pl.instruccionDefecto;
  static const entradaDefecto = pl.entradaDefecto;
  static const salidaDefecto = pl.salidaDefecto;
  static const promptDefecto = pl.promptDefecto;

  List<FilaDataset> porPlantilla({
    int max = 200,
    List<String> listaPremisas = pl.premisasEjemplo,
    List<String> listaPersonajes = pl.personajesEjemplo,
    List<String> listaLugares = pl.lugaresEjemplo,
    String plantillaInstruccion = pl.instruccionDefecto,
    String plantillaEntrada = pl.entradaDefecto,
    String plantillaSalida = pl.salidaDefecto,
  }) =>
      const GeneradorPlantilla().generar(
        max: max,
        listaPremisas: listaPremisas,
        listaPersonajes: listaPersonajes,
        listaLugares: listaLugares,
        plantillaInstruccion: plantillaInstruccion,
        plantillaEntrada: plantillaEntrada,
        plantillaSalida: plantillaSalida,
      );

  Future<List<FilaDataset>> conModelo({
    required int cantidad,
    int largas = 150,
    List<String> listaPremisas = pl.premisasEjemplo,
    List<String> listaPersonajes = pl.personajesEjemplo,
    List<String> listaLugares = pl.lugaresEjemplo,
    String plantillaPrompt = pl.promptDefecto,
    String plantillaInstruccion = pl.instruccionDefecto,
    String plantillaEntrada = pl.entradaDefecto,
    void Function(int hechas, int total)? progreso,
    bool Function()? cancelado,
  }) {
    final p = proveedor;
    if (p == null) throw StateError('Falta configurar el proveedor de modelos');
    return GeneradorModelo(p).generar(
      cantidad: cantidad,
      largas: largas,
      listaPremisas: listaPremisas,
      listaPersonajes: listaPersonajes,
      listaLugares: listaLugares,
      plantillaPrompt: plantillaPrompt,
      plantillaInstruccion: plantillaInstruccion,
      plantillaEntrada: plantillaEntrada,
      progreso: progreso,
      cancelado: cancelado,
    );
  }
}
