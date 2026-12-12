import 'modelo.dart';
import 'plantillas_generacion.dart';

/// Generación combinatoria sin modelo: cruza listas con plantillas.
class GeneradorPlantilla {
  const GeneradorPlantilla();

  List<FilaDataset> generar({
    int max = 200,
    List<String> listaPremisas = premisasEjemplo,
    List<String> listaPersonajes = personajesEjemplo,
    List<String> listaLugares = lugaresEjemplo,
    String plantillaInstruccion = instruccionDefecto,
    String plantillaEntrada = entradaDefecto,
    String plantillaSalida = salidaDefecto,
  }) {
    final premisas = listaONoVacia(listaPremisas, premisasEjemplo);
    final pers = listaONoVacia(listaPersonajes, personajesEjemplo);
    final lugs = listaONoVacia(listaLugares, lugaresEjemplo);
    final out = <FilaDataset>[];
    var i = 0;
    for (final lugar in lugs) {
      for (final personaje in pers) {
        for (final premisa in premisas) {
          if (max > 0 && out.length >= max) return out;
          String x(String tpl) => expandirPlantilla(tpl,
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
}
