import 'dart:convert';
import 'package:lmmlab/kaggle/kaggle_api.dart';

Future<void> main() async {
  final k = Kaggle.desdeEntorno();
  print(const JsonEncoder.withIndent('  ').convert(await k.cuota()));
}
