import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../ejemplos/catalogo.dart';
import '../../kaggle/cuota_kaggle.dart';
import '../../kaggle/kaggle_api.dart' as kd;

import '../../kaggle/kaggle_service.dart';
import '../ajustes_api.dart';
import '../widgets/comunes.dart';

/// Primer ejemplo de Kaggle del tipo pedido (script o cuaderno).
EjemploKernel? _primerEjemploKaggle(bool notebook) {
  for (final e in ejemplosKernel) {
    if (e.vaA('kaggle') && e.notebook == notebook) return e;
  }
  return null;
}

/// Dataset/modelo en Kaggle, por secciones: 1 Cuenta (validar; la
/// credencial vive en Ajustes), 2 Subir, 3 Bajar, 4 Kernel —con modo
/// Script (.py) o Cuaderno (.ipynb) separados—, log y comandos.
class KagglePantalla extends StatefulWidget {
  const KagglePantalla({super.key});

  @override
  State<KagglePantalla> createState() => _KagglePantallaState();
}

class _KagglePantallaState extends State<KagglePantalla>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, initialIndex: 0, vsync: this);
  String _cuotaTexto = '';
  CuotaKaggle? _cuotaDatos;
  final _titulo = TextEditingController(text: 'llm-lab-dataset');
  final _slug = TextEditingController();
  final _archivoRemoto = TextEditingController();
  final _kernelSlug = TextEditingController(text: 'usuario/mi-kernel');
  String _acelerador = 'cpu';
  bool _correr = true;
  bool _cancelarKernel = false;
  String _kernelEstado = '';
  // Kernel: script (.py) y cuaderno (.ipynb) van por separado.
  bool _cuaderno = false;
  String? _kernelRuta;
  EjemploKernel? _ejemploScript = _primerEjemploKaggle(false);
  EjemploKernel? _ejemploCuaderno = _primerEjemploKaggle(true);

  EjemploKernel? get _ejemplo => _cuaderno ? _ejemploCuaderno : _ejemploScript;

  List<EjemploKernel> get _ejemplosDelModo => ejemplosKernel
      .where((e) => e.vaA('kaggle') && e.notebook == _cuaderno)
      .toList();

  Future<void> _elegirKernel() async {
    final r = await elegirPorExtension(_cuaderno ? 'ipynb' : 'py');
    if (r != null && mounted) setState(() => _kernelRuta = r);
  }

  bool _esModelo = false;
  bool _ocupado = false;
  String _estado = 'Subí o bajá archivos, o enviá un kernel';

  KaggleCuenta? get _cuenta {
    final a = AjustesApi.instancia;
    final c = KaggleCuenta(user: a.kaggleUser, key: a.kaggleKey);
    return c.completa ? c : null;
  }

  @override
  void dispose() {
    _titulo.dispose();
    _slug.dispose();
    _archivoRemoto.dispose();
    _kernelSlug.dispose();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _subir() async {
    final cuenta = _cuenta;
    if (cuenta == null) {
      setState(() => _estado = 'Cargá usuario y key de Kaggle en Ajustes');
      return;
    }
    final ruta = await elegirJsonl();
    if (ruta == null) return;
    final k = KaggleService();
    setState(() {
      _ocupado = true;
      _estado = 'Subiendo ${nombreBase(ruta)}…';
    });
    try {
      final archivo = File(ruta);
      final slug = _esModelo
          ? await k.subirModelo(
              cuenta: cuenta, titulo: _titulo.text.trim(), archivo: archivo)
          : await k.subirDataset(
              cuenta: cuenta, titulo: _titulo.text.trim(), archivo: archivo);
      if (mounted) {
        setState(() => _estado = 'Subido: ${cuenta.user}/$slug');
      }
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _bajar() async {
    final cuenta = _cuenta;
    if (cuenta == null) {
      setState(() => _estado = 'Cargá usuario y key de Kaggle en Ajustes');
      return;
    }
    final slug = _slug.text.trim();
    final archivo = _archivoRemoto.text.trim();
    if (slug.isEmpty || archivo.isEmpty) {
      setState(() => _estado = 'Completá el dataset y el nombre remoto');
      return;
    }
    final destino = File('${await carpetaSoporte()}/kaggle_$archivo');
    final k = KaggleService();
    setState(() => _ocupado = true);
    try {
      await k.descargarArchivoDataset(
        cuenta: cuenta,
        datasetSlug: slug,
        archivo: archivo,
        destino: destino,
      );
      if (mounted) setState(() => _estado = 'Bajado: ${destino.path}');
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  // ---------------------------------------------------------- kernel

  /// `owner/nombre` del kernel, o null si el slug está incompleto.
  (String, String)? _ownerSlug() {
    final p = _kernelSlug.text.trim().split('/');
    if (p.length != 2 || p[0].isEmpty || p[1].isEmpty) return null;
    return (p[0], p[1]);
  }

  String get _tokenKaggle => AjustesApi.instancia.kaggleKey.trim();

  /// Manda un notebook (.ipynb) o script (.py) y, si _correr, lo ejecuta.
  Future<void> _subirKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) {
      setState(() => _kernelEstado =
          'Necesitás el token de Kaggle y el slug owner/nombre');
      return;
    }
    final ruta =
        _kernelRuta ?? await elegirPorExtension(_cuaderno ? 'ipynb' : 'py');
    if (ruta == null) return;
    setState(() {
      _ocupado = true;
      _kernelEstado = 'Enviando kernel…';
    });
    try {
      final r = await kd.Kaggle(_tokenKaggle).pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: await File(ruta).readAsString(),
        notebook: _cuaderno,
        acelerador: _acelerador == 'cpu' ? null : _acelerador,
        correr: _correr,
      );
      if (mounted) {
        setState(() => _kernelEstado = 'Kernel enviado: ${jsonEncode(r)}');
      }
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Manda uno de los ejemplos del catálogo como kernel.
  Future<void> _enviarEjemplo() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) {
      setState(() => _kernelEstado =
          'Necesitás el token de Kaggle y el slug owner/nombre');
      return;
    }
    final ej = _ejemplo;
    if (ej == null) {
      setState(() => _kernelEstado =
          'No hay ejemplo de ${_cuaderno ? 'cuaderno' : 'script'} para Kaggle');
      return;
    }
    setState(() {
      _ocupado = true;
      _kernelEstado = 'Enviando ejemplo ${ej.nombre}…';
    });
    try {
      final codigo = await cargarEjemplo(ej);
      final r = await kd.Kaggle(_tokenKaggle).pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: codigo,
        notebook: ej.notebook,
        acelerador: _acelerador == 'cpu' ? null : _acelerador,
        correr: _correr,
      );
      if (mounted) {
        setState(() => _kernelEstado = 'Ejemplo enviado: ${jsonEncode(r)}');
      }
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Flujo de un tirón (igual que bin/correr_script.dart): sube el .py,
  /// hace poll del estado cada 15 s y al terminar trae el log.
  Future<void> _correrKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) {
      setState(() => _kernelEstado =
          'Necesitás el token de Kaggle y el slug owner/nombre');
      return;
    }
    final ruta =
        _kernelRuta ?? await elegirPorExtension(_cuaderno ? 'ipynb' : 'py');
    if (ruta == null) return;
    final k = kd.Kaggle(_tokenKaggle);
    setState(() {
      _ocupado = true;
      _cancelarKernel = false;
      _kernelEstado = 'Subiendo…';
    });
    try {
      await k.pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: await File(ruta).readAsString(),
        notebook: _cuaderno,
        acelerador: _acelerador == 'cpu' ? null : _acelerador,
        correr: true,
      );
      while (!_cancelarKernel) {
        final e = await k.estadoKernel(os.$1, os.$2);
        final estado = '${e['status']}';
        if (!mounted) return;
        setState(() => _kernelEstado = '$estado · ${DateTime.now()}');
        if (estado.contains('COMPLETE') ||
            estado.contains('ERROR') ||
            estado.contains('CANCEL')) {
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 15));
      }
      final s = await k.salidaKernel(os.$1, os.$2);
      final log = '${s['log'] ?? '(sin log)'}';
      if (mounted) {
        setState(() => _kernelEstado =
            log.length > 6000 ? log.substring(log.length - 6000) : log);
      }
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _estadoKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) return;
    try {
      final e = await kd.Kaggle(_tokenKaggle).estadoKernel(os.$1, os.$2);
      if (mounted) {
        setState(() => _kernelEstado = '${e['status'] ?? jsonEncode(e)}');
      }
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    }
  }

  Future<void> _logKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) return;
    try {
      final s = await kd.Kaggle(_tokenKaggle).salidaKernel(os.$1, os.$2);
      final log = '${s['log'] ?? '(sin log)'}';
      if (mounted) {
        setState(() => _kernelEstado =
            log.length > 4000 ? log.substring(log.length - 4000) : log);
      }
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    }
  }

  Future<void> _cuota() async {
    if (_tokenKaggle.isEmpty) {
      setState(() =>
          _cuotaTexto = 'Sin token: cargá usuario/token en Ajustes → Kaggle.');
      return;
    }
    setState(() => _cuotaTexto = 'Consultando cuota…');
    try {
      final q = await kd.Kaggle(_tokenKaggle).cuota();
      final datos = CuotaKaggle.fromJson(q);
      if (!datos.valida) {
        // Nunca JSON crudo en la GUI: detalle solo al log.
        debugPrint('Cuota Kaggle sin parsear: ${jsonEncode(q)}');
        if (mounted) {
          setState(() => _cuotaTexto =
              'No se pudo leer la cuota (formato inesperado).');
        }
        return;
      }
      if (mounted) {
        setState(() {
          _cuotaDatos = datos;
          _cuotaTexto = datos.texto;
        });
      }
    } catch (e) {
      debugPrint('Error consultando cuota Kaggle: $e');
      if (mounted) {
        setState(() => _cuotaTexto = 'No se pudo consultar la cuota.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hayCuenta = _cuenta != null;
    final cs = Theme.of(context).colorScheme;

    Widget tarjeta(IconData icono, String titulo, String detalle, String boton,
            VoidCallback alTocar) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant),
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icono, color: const Color(0xFF4F8CFF)),
                const SizedBox(width: 8),
                Text(titulo,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 6),
              Text(detalle, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F8CFF),
                      side: const BorderSide(color: Color(0xFF2456C8))),
                  onPressed: alTocar,
                  child: Text(boton),
                ),
              ),
            ]),
          ),
        );

    return Column(children: [
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: Row(children: [
          const Text('LLMLab',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(width: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF2456C8),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text('K  Kaggle',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          const Spacer(),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2456C8),
                foregroundColor: Colors.white),
            onPressed: () => _tabs.animateTo(1),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Nuevo kernel'),
          ),
        ]),
      ),
      TabBar(controller: _tabs, tabs: const [
        Tab(icon: Icon(Icons.dashboard_rounded), text: 'Resumen'),
        Tab(icon: Icon(Icons.terminal_rounded), text: 'Kernel'),
        Tab(icon: Icon(Icons.folder_rounded), text: 'Archivos'),
      ]),
      Expanded(
        child: Theme(
          // Botones grandes y legibles en Kernel/Archivos.
          data: Theme.of(context).copyWith(
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  textStyle: const TextStyle(fontSize: 15)),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  textStyle: const TextStyle(fontSize: 15)),
            ),
          ),
          child: TabBarView(controller: _tabs, children: [
        ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Kaggle',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          const Text(
              'Gestiona tus kernels, datasets y modelos de Kaggle. '
              'Controla tu cuota GPU y recursos del entorno.',
              style: TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: const Color(0xFF4F8CFF).withValues(alpha: .5)),
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.schedule_rounded, color: Color(0xFF4F8CFF)),
                const SizedBox(width: 8),
                const Text('Cuota GPU semanal',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                      hayCuenta
                          ? Icons.check_circle_rounded
                          : Icons.info_outline_rounded,
                      size: 16),
                  label:
                      Text(hayCuenta ? 'Cuenta cargada' : 'Sin cuenta cargada'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      _cuotaDatos?.gpu?.texto ??
                          (_cuotaTexto.isEmpty
                              ? '— / — horas'
                              : 'Cuota consultada'),
                      style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF4F8CFF))),
                  const Text('Horas utilizadas esta semana',
                      style: TextStyle(fontSize: 12)),
                ]),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 10),
                        // Sin cuota consultada la barra va vacía: el % real
                        // sale de Consultar cuota, no se inventa.
                        LinearProgressIndicator(
                          value: _cuotaDatos?.gpu?.fraccion ?? 0,
                          minHeight: 8,
                          borderRadius: BorderRadius.circular(4),
                          backgroundColor: cs.surfaceContainerHighest,
                          color: const Color(0xFF4F8CFF),
                        ),
                        const SizedBox(height: 6),
                        Text(
                            _cuotaTexto.isEmpty
                                ? 'Utilizado: — · Quedan — horas '
                                    '(consultá la cuota con tu cuenta)'
                                : _cuotaTexto,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          onPressed: _ocupado ? null : _cuota,
                          icon: const Icon(Icons.speed_rounded),
                          label: const Text('Consultar cuota'),
                        ),
                      ]),
                ),
                const SizedBox(width: 20),
                // Recursos reales del selector de acelerador del kernel;
                // la guía lista P100, retirado en Kaggle: no va.
                const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Recursos disponibles',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                      SizedBox(height: 4),
                      Text('GPU: T4', style: TextStyle(fontSize: 12)),
                      Text('TPU: v5e-8', style: TextStyle(fontSize: 12)),
                      Text('CPU: sin cuota GPU/TPU',
                          style: TextStyle(fontSize: 12)),
                    ]),
              ]),
            ]),
          ),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tarjeta(
                Icons.terminal_rounded,
                'Kernels',
                'Ejecutá un script .py o cuaderno .ipynb '
                    '(Ejecutar + log) y mirá estado y log.',
                'Ir a Kernel',
                () => _tabs.animateTo(1)),
            const SizedBox(width: 10),
            tarjeta(
                Icons.storage_rounded,
                'Datasets',
                'Subí un dataset o bajá un archivo de uno remoto.',
                'Subir / bajar', () {
              setState(() => _esModelo = false);
              _tabs.animateTo(2);
            }),
            const SizedBox(width: 10),
            tarjeta(Icons.view_in_ar_rounded, 'Modelos',
                'Subí un modelo a tu cuenta de Kaggle.', 'Subir modelo', () {
              setState(() => _esModelo = true);
              _tabs.animateTo(2);
            }),
          ]),
          if (_ocupado) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 6),
          Text(_estado, style: const TextStyle(fontSize: 12)),
                ]),
        ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              'Script y cuaderno van por separado: elegí el tipo, '
              'el archivo o un ejemplo de ese tipo, y ejecutá.',
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          TextField(
            controller: _kernelSlug,
            decoration: const InputDecoration(
                labelText: 'slug owner/nombre',
                border: OutlineInputBorder(),
                isDense: true),
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                  value: false,
                  icon: Icon(Icons.code_rounded),
                  label: Text('Script (.py)')),
              ButtonSegment(
                  value: true,
                  icon: Icon(Icons.book_rounded),
                  label: Text('Cuaderno (.ipynb)')),
            ],
            selected: {_cuaderno},
            onSelectionChanged: _ocupado
                ? null
                : (s) => setState(() {
                      _cuaderno = s.first;
                      _kernelRuta = null;
                    }),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _ocupado ? null : _elegirKernel,
            icon: const Icon(Icons.folder_open_rounded),
            label: Text(_kernelRuta == null
                ? (_cuaderno ? 'Elegir cuaderno .ipynb' : 'Elegir script .py')
                : nombreBase(_kernelRuta!)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Acelerador:'),
              DropdownButton<String>(
                value: _acelerador,
                items: const [
                  DropdownMenuItem(value: 'cpu', child: Text('CPU')),
                  DropdownMenuItem(
                      value: 'NvidiaTeslaT4', child: Text('GPU T4')),
                  DropdownMenuItem(value: 'TpuV5E8', child: Text('TPU v5e-8')),
                ],
                onChanged: (v) => setState(() => _acelerador = v ?? 'cpu'),
              ),
              FilterChip(
                label: const Text('Ejecutar al subir'),
                selected: _correr,
                onSelected: (v) => setState(() => _correr = v),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('Ejemplo para enviar (de este tipo):'),
          const SizedBox(height: 4),
          if (_ejemplosDelModo.isEmpty)
            const Text('Sin ejemplos de este tipo para Kaggle.',
                style: TextStyle(fontSize: 12))
          else
            DropdownButton<EjemploKernel>(
              value: _ejemplo,
              isExpanded: true,
              isDense: true,
              items: [
                for (final e in _ejemplosDelModo)
                  DropdownMenuItem(
                    value: e,
                    child: Text('Ejemplo: ${e.nombre}',
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _ocupado
                  ? null
                  : (v) {
                      if (v == null) return;
                      setState(() {
                        if (_cuaderno) {
                          _ejemploCuaderno = v;
                        } else {
                          _ejemploScript = v;
                        }
                      });
                    },
            ),
          const SizedBox(height: 8),
          const Text('Comandos:',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: _ocupado ? null : _correrKernel,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Ejecutar + log'),
            ),
            FilledButton.tonalIcon(
              onPressed: _ocupado ? null : _subirKernel,
              icon: const Icon(Icons.rocket_launch_rounded),
              label: const Text('Subir kernel'),
            ),
            OutlinedButton.icon(
              onPressed: (_ocupado || _ejemplo == null) ? null : _enviarEjemplo,
              icon: const Icon(Icons.send_rounded),
              label: const Text('Enviar ejemplo'),
            ),
          ]),
          const SizedBox(height: 8),
          const Text('Consultar:', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _estadoKernel,
              icon: const Icon(Icons.query_stats_rounded),
              label: const Text('Estado'),
            ),
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _logKernel,
              icon: const Icon(Icons.receipt_long_rounded),
              label: const Text('Log'),
            ),
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _cuota,
              icon: const Icon(Icons.speed_rounded),
              label: const Text('Cuota'),
            ),
            if (_ocupado && !_cancelarKernel)
              OutlinedButton.icon(
                onPressed: () => setState(() => _cancelarKernel = true),
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Detener'),
              ),
          ]),
          if (_kernelEstado.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Log / salida',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: SingleChildScrollView(
                  child: SelectableText(_kernelEstado,
                      style: const TextStyle(
                          fontSize: 11, fontFamily: 'monospace')),
                ),
              ),
            ),
          ]
        ]),
        ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Subir dataset o modelo',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _titulo,
                decoration: const InputDecoration(
                    labelText: 'Título (dataset o modelo)',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Dataset')),
                ButtonSegment(value: true, label: Text('Modelo')),
              ],
              selected: {_esModelo},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _esModelo = s.first),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: _ocupado ? null : _subir,
              icon: const Icon(Icons.upload_rounded),
              label: Text(_esModelo ? 'Subir modelo' : 'Subir dataset'),
            ),
          ]),
          const Divider(height: 40),

          const Text('Bajar un archivo de un dataset',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _slug,
                decoration: const InputDecoration(
                    labelText: 'dataset slug',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _archivoRemoto,
                decoration: const InputDecoration(
                    labelText: 'archivo remoto',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _ocupado ? null : _bajar,
            icon: const Icon(Icons.download_rounded),
            label: const Text('Bajar archivo'),
          ),
        ]),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Row(children: [
          Icon(
              hayCuenta
                  ? Icons.check_circle_rounded
                  : Icons.info_outline_rounded,
              size: 16,
              color: hayCuenta ? Colors.greenAccent : cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
                hayCuenta
                    ? 'Cuenta de Kaggle cargada como ${_cuenta!.user} '
                        '(usuario/token en Ajustes → Kaggle).'
                    : 'Sin cuenta cargada: completá usuario/token en '
                        'Ajustes → Kaggle.',
                style: const TextStyle(fontSize: 12)),
          ),
        ]),
      ),
    ]);
  }
}
