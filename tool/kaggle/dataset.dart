import 'dart:io';
import 'package:lmmlab/kaggle/kaggle_api.dart';

/// Crear:   dart run bin/dataset.dart crear owner mi-dataset archivo.csv
/// Version: dart run bin/dataset.dart version owner mi-dataset archivo.csv
Future<void> main(List<String> args) async {
  final k = Kaggle.desdeEntorno();
  final archivos = [File(args[3])];
  final r = args[0] == 'crear'
      ? await k.crearDataset(
          owner: args[1], slug: args[2], titulo: args[2], archivos: archivos)
      : await k.versionDataset(
          owner: args[1],
          slug: args[2],
          notas: 'nueva version',
          archivos: archivos);
  print(r);
}
