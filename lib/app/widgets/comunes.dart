import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../i18n.dart';

/// Elige un archivo JSONL (o cualquiera) y devuelve su ruta.
Future<String?> elegirJsonl() async {
  final r = await FilePicker.platform
      .pickFiles(allowMultiple: false, dialogTitle: t('comun.elegir_archivo'));
  return r?.files.single.path;
}

/// Elige un archivo de una extensión (ej. 'py', 'ipynb') y devuelve su ruta.
Future<String?> elegirPorExtension(String ext) async {
  final r = await FilePicker.platform.pickFiles(
    dialogTitle: t('comun.elegir_archivo'),
    allowMultiple: false,
    type: FileType.custom,
    allowedExtensions: [ext],
  );
  return r?.files.single.path;
}

/// Elige varios archivos y devuelve sus rutas.
Future<List<String>> elegirVarios() async {
  final r = await FilePicker.platform
      .pickFiles(allowMultiple: true, dialogTitle: t('comun.elegir_archivos'));
  return [
    for (final f in r?.files ?? const [])
      if (f.path != null) f.path!
  ];
}

String nombreBase(String ruta) => ruta.split(RegExp(r'[\\/]')).last;

/// Hermano del archivo con un sufijo antes de la extensión.
String conSufijo(String ruta, String sufijo) {
  final i = ruta.lastIndexOf('.');
  if (i <= 0) return '${ruta}_$sufijo';
  return '${ruta.substring(0, i)}_$sufijo${ruta.substring(i)}';
}

Future<String> carpetaSoporte() async =>
    (await getApplicationSupportDirectory()).path;

/// Elige dónde guardar un archivo (diálogo de guardar del sistema).
Future<String?> elegirDestinoGuardar(String nombreSugerido) async {
  return FilePicker.platform.saveFile(
      dialogTitle: t('comun.guardar_archivo'), fileName: nombreSugerido);
}
