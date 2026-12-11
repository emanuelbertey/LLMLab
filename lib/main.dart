import 'package:flutter/material.dart';

import 'app/arranque.dart';
import 'app/dev_cli.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  // Primero la pass; Arranque luego carga Settings y los ajustes.
  // Con --dev (Linux/Windows) entra directo con pass 1234.
  runApp(Arranque(dev: DevCli.parse(args)));
}
