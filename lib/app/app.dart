import 'dart:io';

import 'package:flutter/material.dart';

import '../services/settings.dart';
import 'i18n.dart';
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
      listenable: Listenable.merge([Settings.instance, I18n.instance]),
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
          // No const: al cambiar idioma/tema tiene que redibujar
          // todas las secciones (con const, Flutter salta el rebuild).
          home: Shell(),
        );
      },
    );
  }
}

/// [id] es la identidad interna (comparaciones); [clave] es la
/// etiqueta visible traducida (`app.seccion_*`).
class _Seccion {
  final String id;
  final String clave;
  final IconData icono;
  final Widget pantalla;
  const _Seccion(this.id, this.clave, this.icono, this.pantalla);

  String get titulo => t(clave);
}

final _secciones = <_Seccion>[
  const _Seccion('datasets', 'app.seccion_datasets', Icons.science_outlined,
      DatasetsPantalla()),
  const _Seccion('traducir', 'app.seccion_traducir', Icons.language_outlined,
      TraducirPantalla()),
  const _Seccion('generar', 'app.seccion_generar', Icons.auto_awesome_outlined,
      GenerarPantalla()),
  const _Seccion('validar', 'app.seccion_validar', Icons.checklist_outlined,
      ValidarPantalla()),
  const _Seccion(
      'colab', 'app.seccion_colab', Icons.extension_outlined, ColabPantalla()),
  const _Seccion(
      'kaggle', 'app.seccion_kaggle', Icons.science_rounded, KagglePantalla()),
  const _Seccion('ajustes', 'app.seccion_ajustes', Icons.settings_outlined,
      AjustesPantalla()),
];

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _indice = 0;
  final _generarKey = GlobalKey<GenerarPantallaState>();
  final _kaggleKey = GlobalKey<KagglePantallaState>();
  final _colabKey = GlobalKey<ColabPantallaState>();
  final _datasetsKey = GlobalKey<DatasetsPantallaState>();
  final _traducirKey = GlobalKey<TraducirPantallaState>();
  final _validarKey = GlobalKey<ValidarPantallaState>();
  final _ajustesKey = GlobalKey<AjustesPantallaState>();
  final _cuerpoKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // La barra superior lee el estado de la pantalla (pestanas); en
    // el primer frame todavia no monto: redibujar una vez montada.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final escritorio =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final cuerpo = IndexedStack(
      key: _cuerpoKey,
      index: _indice,
      children: [
        for (var i = 0; i < _secciones.length; i++)
          if (_secciones[i].id == 'datasets')
            DatasetsPantalla(key: _datasetsKey, encabezadoExterno: escritorio)
          else if (_secciones[i].id == 'traducir')
            TraducirPantalla(key: _traducirKey, encabezadoExterno: escritorio)
          else if (_secciones[i].id == 'validar')
            ValidarPantalla(key: _validarKey, encabezadoExterno: escritorio)
          else if (_secciones[i].id == 'ajustes')
            AjustesPantalla(key: _ajustesKey, encabezadoExterno: escritorio)
          else if (_secciones[i].id == 'colab')
            ColabPantalla(key: _colabKey, encabezadoExterno: escritorio)
          else if (_secciones[i].id == 'kaggle')
            KagglePantalla(key: _kaggleKey, encabezadoExterno: escritorio)
          else if (_secciones[i].id == 'generar')
            GenerarPantalla(
                key: _generarKey,
                encabezadoExterno: escritorio,
                onIrAAjustes: () => setState(() =>
                    _indice = _secciones.indexWhere((s) => s.id == 'ajustes')))
          else
            _secciones[i].pantalla,
      ],
    );
    if (escritorio) {
      final cs = Theme.of(context).colorScheme;
      final esGenerar = _secciones[_indice].id == 'generar';
      final barra = Container(
        width: 216,
        margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Column(children: [
          const SizedBox(height: 16),
          for (var i = 0; i < _secciones.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
                    if (_secciones[i].id == 'kaggle')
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
                          color: i == _indice ? Colors.white : cs.onSurface),
                    const SizedBox(width: 16),
                    Text(_secciones[i].titulo,
                        style: TextStyle(
                            fontSize: 16,
                            color: i == _indice ? Colors.white : Colors.white)),
                  ]),
                ),
              ),
            ),
        ]),
      );
      // Barra superior COMÚN en todas las secciones (icono + LLMLab +
      // badge), misma altura fija siempre: cambiar de pestaña no
      // desplaza nada. Solo Generar suma sus pestañas centradas y
      // acciones en esa misma barra.
      Widget barraSuperior() {
        // Todas las secciones: su barra superior a lo largo con sus
        // pestanas/acciones de ventana a la derecha. Ninguna vacia.
        final id = _secciones[_indice].id;
        final externa = switch (id) {
          'datasets' => (
              _datasetsKey.currentState?.cambios,
              _datasetsKey.currentState?.encabezado
            ),
          'traducir' => (
              _traducirKey.currentState?.cambios,
              _traducirKey.currentState?.encabezado
            ),
          'validar' => (
              _validarKey.currentState?.cambios,
              _validarKey.currentState?.encabezado
            ),
          'ajustes' => (
              _ajustesKey.currentState?.cambios,
              _ajustesKey.currentState?.encabezado
            ),
          _ => null,
        };
        if (externa != null && externa.$1 != null) {
          return ListenableBuilder(
            listenable: externa.$1!,
            builder: (context, _) => externa.$2!(context),
          );
        }
        if (id == 'colab') {
          return ListenableBuilder(
            listenable: _colabKey.currentState!.cambios,
            builder: (context, _) =>
                _colabKey.currentState!.encabezado(context),
          );
        }
        if (_secciones[_indice].id == 'kaggle') {
          return ListenableBuilder(
            listenable: _kaggleKey.currentState!.cambios,
            builder: (context, _) =>
                _kaggleKey.currentState!.encabezado(context),
          );
        }
        if (esGenerar) {
          return ListenableBuilder(
            listenable: _generarKey.currentState!.cambios,
            builder: (context, _) =>
                _generarKey.currentState!.encabezado(context),
          );
        }
        final seccion = _secciones[_indice];
        return Container(
          height: 76,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/icon.png',
                  width: 44, height: 44, fit: BoxFit.contain),
            ),
            const SizedBox(width: 10),
            const Text('LLMLab',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(width: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [
                  Color(0xFF2B5CFF),
                  Color(0xFF7C5CFC),
                ]),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(seccion.titulo,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ]),
        );
      }

      // Barra superior a lo largo de TODA la ventana (de punta a
      // punta, tambien sobre la barra izquierda), altura fija 76 en
      // todas las secciones: nada se desplaza al cambiar de pestana.
      return Scaffold(
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: barraSuperior(),
          ),
          Expanded(
            child: Row(children: [
              barra,
              Expanded(child: cuerpo),
            ]),
          ),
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
