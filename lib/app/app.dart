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
  const _Seccion('Datasets', Icons.storage_rounded, DatasetsPantalla()),
  const _Seccion('Traducir', Icons.language_rounded, TraducirPantalla()),
  const _Seccion('Generar', Icons.auto_awesome_rounded, GenerarPantalla()),
  const _Seccion('Validar', Icons.checklist_rounded, ValidarPantalla()),
  const _Seccion('Colab', Icons.extension_rounded, ColabPantalla()),
  const _Seccion('Kaggle', Icons.science_rounded, KagglePantalla()),
  const _Seccion('Ajustes', Icons.settings_rounded, AjustesPantalla()),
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
    final escritorio = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final cuerpo = IndexedStack(
      index: _indice,
      children: [for (final s in _secciones) s.pantalla],
    );
    if (escritorio) {
      final cs = Theme.of(context).colorScheme;
      return Scaffold(
        body: Row(children: [
          Container(
            width: 96,
            color: cs.surfaceContainerLowest,
            child: Column(children: [
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset('assets/icon.png',
                    width: 52, height: 52, fit: BoxFit.cover),
              ),
              const SizedBox(height: 20),
              for (var i = 0; i < _secciones.length; i++)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _indice = i),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: i == _indice
                            ? cs.primaryContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(children: [
                        Icon(_secciones[i].icono,
                            size: 26,
                            color: i == _indice
                                ? cs.onPrimaryContainer
                                : cs.onSurfaceVariant),
                        const SizedBox(height: 4),
                        Text(_secciones[i].titulo,
                            style: TextStyle(
                                fontSize: 12,
                                color: i == _indice
                                    ? cs.onPrimaryContainer
                                    : cs.onSurfaceVariant)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          const VerticalDivider(width: 1),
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
