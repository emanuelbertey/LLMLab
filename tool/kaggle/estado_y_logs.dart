import 'dart:io';
import 'package:lmmlab/kaggle/kaggle_api.dart';

/// dart run bin/estado_y_logs.dart owner mi-kernel
/// Poll de estado cada 15 s y al final imprime el log. Sin quedarse mirando la web.
Future<void> main(List<String> args) async {
  final k = Kaggle.desdeEntorno();
  final owner = args[0], slug = args[1];
  while (true) {
    final e = await k.estadoKernel(owner, slug);
    final estado = '${e['status']}';
    print('${DateTime.now()} estado: $estado');
    if (estado.contains('COMPLETE') ||
        estado.contains('ERROR') ||
        estado.contains('CANCEL')) break;
    await Future<void>.delayed(const Duration(seconds: 15));
  }
  final salida = await k.salidaKernel(owner, slug);
  stdout.writeln(salida['log'] ?? '(sin log)');
  print('archivos: ${salida['files']}');
}
