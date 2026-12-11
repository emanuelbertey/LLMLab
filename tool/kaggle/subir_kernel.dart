import 'dart:io';
import 'package:lmmlab/kaggle/kaggle_api.dart';

/// dart run bin/subir_kernel.dart owner/mi-kernel ejemplo_kernel/kernel.py [NvidiaTeslaT4|TpuV5E8|cpu] [--no-run]
Future<void> main(List<String> args) async {
  final k = Kaggle.desdeEntorno();
  final slug = args[0];
  final archivo = File(args[1]);
  final acc = args.length > 2 && args[2] != 'cpu' ? args[2] : null;
  final r = await k.pushKernel(
    slug: slug,
    titulo: slug.split('/').last,
    codigo: await archivo.readAsString(),
    notebook: archivo.path.endsWith('.ipynb'),
    acelerador: acc,
    correr: !args.contains('--no-run'),
  );
  print(r);
}
