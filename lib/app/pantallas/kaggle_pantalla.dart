import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../ejemplos/catalogo.dart';
import '../../kaggle/kaggle_api.dart' as kd;

import '../../kaggle/kaggle_service.dart';
import '../ajustes_api.dart';
import '../widgets/comunes.dart';

/// Dataset/modelo en Kaggle: validar cuenta, subir y bajar.
///
/// El kernel (mandar notebooks y ejecutar código) lo agrega el otro
/// agente en lib/kaggle; acá se sumará cuando esté.
class KagglePantalla extends StatefulWidget {
  const KagglePantalla({super.key});

  @override
  State<KagglePantalla> createState() => _KagglePantallaState();
}

class _KagglePantallaState extends State<KagglePantalla> {
  final _titulo = TextEditingController(text: 'llm-lab-dataset');
  final _slug = TextEditingController();
  final _archivoRemoto = TextEditingController();
  final _kernelSlug = TextEditingController(text: 'usuario/mi-kernel');
  String _acelerador = 'cpu';
  bool _correr = true;
  bool _cancelarKernel = false;
  String _kernelEstado = '';
  EjemploKernel _ejemplo =
      ejemplosKernel.firstWhere((e) => e.vaA('kaggle'));
  bool _esModelo = false;
  bool _ocupado = false;
  String _estado = 'Validá la cuenta y subí o bajá archivos';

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
    super.dispose();
  }

  Future<void> _validar() async {
    final cuenta = _cuenta;
    if (cuenta == null) {
      setState(() => _estado = 'Cargá usuario y key de Kaggle en Ajustes');
      return;
    }
    final k = KaggleService();
    setState(() => _ocupado = true);
    try {
      await k.validar(cuenta);
      final usado = await k.espacioUsado(cuenta);
      if (mounted) {
        setState(() => _estado = 'Cuenta OK · datasets '
            '${_gb(usado.datasets)} · modelos ${_gb(usado.modelos)}');
      }
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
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

  String _gb(int bytes) => '${(bytes / 1e9).toStringAsFixed(1)} GB';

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
    final ruta = await elegirJsonl();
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
        notebook: ruta.toLowerCase().endsWith('.ipynb'),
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
    setState(() {
      _ocupado = true;
      _kernelEstado = 'Enviando ejemplo ${_ejemplo.nombre}…';
    });
    try {
      final codigo = await cargarEjemplo(_ejemplo);
      final r = await kd.Kaggle(_tokenKaggle).pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: codigo,
        notebook: _ejemplo.notebook,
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
    final ruta = await elegirJsonl();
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
        notebook: ruta.toLowerCase().endsWith('.ipynb'),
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

  Future<void> _estadoKernel() async {    final os = _ownerSlug();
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
        setState(() =>
            _kernelEstado = log.length > 4000 ? log.substring(log.length - 4000) : log);
      }
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    }
  }

  Future<void> _cuota() async {
    if (_tokenKaggle.isEmpty) return;
    try {
      final q = await kd.Kaggle(_tokenKaggle).cuota();
      if (mounted) setState(() => _kernelEstado = jsonEncode(q));
    } catch (e) {
      if (mounted) setState(() => _kernelEstado = 'ERROR: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Kaggle',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text('Dataset/modelo: subir y bajar. El kernel se suma aparte.',
          style: TextStyle(fontSize: 12)),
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
        OutlinedButton.icon(
          onPressed: _ocupado ? null : _validar,
          icon: const Icon(Icons.verified_user_rounded),
          label: const Text('Validar cuenta'),
        ),
        FilledButton.icon(
          onPressed: _ocupado ? null : _subir,
          icon: const Icon(Icons.upload_rounded),
          label: Text(_esModelo ? 'Subir modelo' : 'Subir dataset'),
        ),
      ]),
      const Divider(height: 24),
      const Text('Bajar de un dataset',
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
      const Divider(height: 24),
      const Text('Kernel: enviar notebook (.ipynb) o script (.py)',
          style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      TextField(
        controller: _kernelSlug,
        decoration: const InputDecoration(
            labelText: 'slug owner/nombre',
            border: OutlineInputBorder(),
            isDense: true),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String>(
            value: _acelerador,
            items: const [
              DropdownMenuItem(value: 'cpu', child: Text('CPU')),
              DropdownMenuItem(value: 'NvidiaTeslaT4', child: Text('GPU T4')),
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
      DropdownButton<EjemploKernel>(
        value: _ejemplo,
        isExpanded: true,
        isDense: true,
        items: [
          for (final e in ejemplosKernel.where((e) => e.vaA('kaggle')))
            DropdownMenuItem(
              value: e,
              child: Text('Ejemplo: ${e.nombre}',
                  overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _ejemplo = v);
        },
      ),
      const SizedBox(height: 8),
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
          onPressed: _ocupado ? null : _enviarEjemplo,
          icon: const Icon(Icons.example_rounded),
          label: const Text('Enviar ejemplo'),
        ),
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
        const SizedBox(height: 8),
        SelectableText(_kernelEstado,
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
      ],
      const SizedBox(height: 12),
      if (_ocupado) const LinearProgressIndicator(),
      Text(_estado, style: const TextStyle(fontSize: 12)),
    ]);
  }
}
