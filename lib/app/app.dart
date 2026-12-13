import 'dart:io';

import 'package:flutter/material.dart';

import '../services/settings.dart';
import 'pantallas/ajustes_pantalla.dart';
import 'pantallas/colab_pantalla.dart';
import 'pantallas/datasets_pantalla.dart';
import 'pantallas/generar_pantalla.dart';
import 'pantallas/kaggle_pantalla.dart';
import 'pantallas/traducir_pantalla.dart';
import 'pantallas/validar_pantalla.dart';

/// Aplicación: una sola shell con secciones.
///
/// En escritorio (Windows/Linux) usa NavigationRail; en Android una
/// barra inferior. Las pantallas no saben nada de esto.
class LlmLabApp extends StatelessWidget {
  const LlmLabApp({super.key});

  ThemeMode get _modo => switch (Settings.instance.tema) {
        'claro' => ThemeMode.light,
        'sistema' => ThemeMode.system,
        _ => ThemeMode.dark,
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) {
        final claro = ColorScheme.fromSeed(
            seedColor: const Color(0xFF4F8CFF), brightness: Brightness.light);
        final oscuro = ColorScheme.fromSeed(
            seedColor: const Color(0xFF4F8CFF), brightness: Brightness.dark);
        return MaterialApp(
          title: 'lmmlab',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(useMaterial3: true, colorScheme: claro),
          darkTheme: ThemeData(useMaterial3: true, colorScheme: oscuro),
          themeMode: _modo,
          home: const Shell(),
        );
      },
    );
  }
}

class _Seccion {
  final String titulo;
  final IconData icono;
  final Widget pantalla;
  const _Seccion(this.titulo, this.icono, this.pantalla);
}

final _secciones = <_Seccion>[
  const _Seccion('Datasets', Icons.storage_outlined, DatasetsPantalla()),
  const _Seccion('Traducir', Icons.language_outlined, TraducirPantalla()),
  const _Seccion('Generar', Icons.auto_awesome_outlined, GenerarPantalla()),
  const _Seccion('Validar', Icons.check_circle_outline, ValidarPantalla()),
  const _Seccion('Colab', Icons.extension_outlined, ColabPantalla()),
  const _Seccion('Kaggle', Icons.science_rounded, KagglePantalla()),
  const _Seccion('Ajustes', Icons.settings_outlined, AjustesPantalla()),
];

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _indice = 0;

  @override
  Widget build(BuildContext context) {
    final escritorio =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final cuerpo = IndexedStack(
      index: _indice,
      children: [for (final s in _secciones) s.pantalla],
    );
    if (escritorio) {
      final cs = Theme.of(context).colorScheme;
      return Scaffold(
        body: Row(children: [
          Container(
            width: 216,
            margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(children: [
              const SizedBox(height: 24),
              Icon(Icons.science_outlined,
                  size: 36, color: cs.onSurfaceVariant),
              const SizedBox(height: 24),
              for (var i = 0; i < _secciones.length; i++)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(26),
                    onTap: () => setState(() => _indice = i),
                    child: Container(
                      height: 54,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: BoxDecoration(
                        color: i == _indice ? const Color(0xFF2F6BFF) : null,
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: Row(children: [
                        if (_secciones[i].titulo == 'Kaggle')
                          SizedBox(
                            width: 26,
                            height: 26,
                            child: Center(
                              child: Text('K',
                                  style: TextStyle(
                                      fontSize: 22,
                                      color: i == _indice
                                          ? Colors.white
                                          : cs.onSurface,
                                      fontWeight: FontWeight.bold)),
                            ),
                          )
                        else
                          Icon(_secciones[i].icono,
                              size: 26,
                              color:
                                  i == _indice ? Colors.white : cs.onSurface),
                        const SizedBox(width: 16),
                        Text(_secciones[i].titulo,
                            style: TextStyle(
                                fontSize: 16,
                                color: i == _indice
                                    ? Colors.white
                                    : cs.onSurface)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          Expanded(child: cuerpo),
        ]),
      );
    }
    return Scaffold(
      body: cuerpo,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _indice,
        onDestinationSelected: (i) => setState(() => _indice = i),
        destinations: [
          for (final s in _secciones)
            NavigationDestination(icon: Icon(s.icono), label: s.titulo),
        ],
      ),
    );
  }
}
