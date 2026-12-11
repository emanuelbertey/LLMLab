import 'dart:io';
import 'package:lmmlab/kaggle/kaggle_api.dart';

/// Estilo Colab CLI: un solo comando corre un .py en Kaggle y trae el log.
///
///   dart run bin/correr_script.dart tu-usuario/mi-script ejemplo_kernel/kernel.py
///   dart run bin/correr_script.dart tu-usuario/mi-script ejemplo_kernel/kernel.py NvidiaTeslaT4
///   dart run bin/correr_script.dart tu-usuario/mi-script ejemplo_kernel/kernel.py TpuV5E8
Future<void> main(List<String> args) async {
  final k = Kaggle.desdeEntorno();
  final slug = args[0]; // owner/nombre
  final archivo = File(args[1]);
  final acc = args.length > 2 && args[2] != 'cpu' ? args[2] : null;
  final owner = slug.split('/').first;
  final nombre = slug.split('/').last;

  print('subiendo ${archivo.path} como $slug (${acc ?? 'cpu'})...');
  print(await k.pushKernel(
    slug: slug,
    titulo: nombre,
    codigo: await archivo.readAsString(),
    acelerador: acc,
  ));

  while (true) {
    final e = await k.estadoKernel(owner, nombre);
    final estado = '${e['status']}';
    print('${DateTime.now()} $estado');
    if (estado.contains('COMPLETE') ||
        estado.contains('ERROR') ||
        estado.contains('CANCEL')) break;
    await Future<void>.delayed(const Duration(seconds: 15));
  }

  final salida = await k.salidaKernel(owner, nombre);
  stdout.writeln(salida['log'] ?? '(sin log)');
}
