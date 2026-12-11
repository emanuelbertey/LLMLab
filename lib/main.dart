import 'package:flutter/material.dart';

import 'app/arranque.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Primero la pass; Arranque luego carga Settings y los ajustes.
  runApp(const Arranque());
}
