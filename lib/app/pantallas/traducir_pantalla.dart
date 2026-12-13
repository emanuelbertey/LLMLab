import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../translate/proveedor_openai.dart';
import '../../translate/traductor_dataset.dart';
import '../ajustes_api.dart';
import '../widgets/comunes.dart';

class TraducirPantalla extends StatefulWidget {
  const TraducirPantalla({super.key});

  @override
  State<TraducirPantalla> createState() => _TraducirPantallaState();
}

class _TraducirPantallaState extends State<TraducirPantalla> {
  String? _entrada;
  bool _corriendo = false;
  bool _cancelar = false;
  ProgresoTraduccion? _progreso;
  ResultadoValidacion? _validacion;
  String _estado = 'Elegí un JSONL y traducí (checkpoint: reanuda solo)';

  /// Destino editable: por defecto junto al de entrada con sufijo del
  /// idioma. Se puede cambiar, pero el checkpoint reanuda por este path:
  /// si se cambia, empieza un archivo nuevo.
  final _salidaCtrl = TextEditingController();

  String get _salida => _salidaCtrl.text.trim();

  @override
  void dispose() {
    _salidaCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirSalida() async {
    final r = await FilePicker.platform.saveFile(
      dialogTitle: 'Guardar traducción como…',
      fileName: _salida.isEmpty ? 'traducido.jsonl' : nombreBase(_salida),
    );
    if (r != null) setState(() => _salidaCtrl.text = r);
  }

  /// On Android there is no appendable stream to a SAF path in pure
  /// Dart, so the checkpoint goes to an app-internal file and is
  /// exported once to the destination the user picks.
  Future<void> _exportar(String ruta) async {
    final f = File(ruta);
    if (!await f.exists()) return;
    final bytes = await f.readAsBytes();
    final destino = await FilePicker.platform.saveFile(
      dialogTitle: 'Exportar traducción a…',
      fileName: nombreBase(ruta),
      bytes: bytes,
    );
    if (!mounted) return;
    setState(() => _estado = destino == null
        ? 'Exportación cancelada: el checkpoint interno se conserva'
        : 'Exportado a $destino (${bytes.length} bytes)');
  }

  Future<void> _traducir() async {
    final r = await elegirJsonl();
    if (r == null) return;
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) {
      setState(() => _estado = 'Configurá endpoint, modelo y API key en Ajustes');
      return;
    }
    _entrada = r;
    // Default destination: next to the input, with the target language
    // suffix. The user can change it below before translating.
    if (_salidaCtrl.text.trim().isEmpty) {
      _salidaCtrl.text = Platform.isAndroid
          ? '${await carpetaSoporte()}/traduccion_${nombreBase(r)}'
          : conSufijo(r, '_${AjustesApi.instancia.idiomaDestino}');
    }
    final proveedor = ProveedorOpenAI(cfg);
    final traductor = TraductorDataset(proveedor);
    setState(() {
      _corriendo = true;
      _cancelar = false;
      _progreso = null;
      _validacion = null;
      _estado = 'Traduciendo…';
    });
    try {
      final n = await traductor.ejecutar(
        rutaEntrada: r,
        rutaSalida: _salida,
        progreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
        cancelado: () => _cancelar,
      );
      if (mounted) {
        setState(() => _estado = _cancelar
            ? 'Cancelado: lo hecho quedó guardado'
            : 'Listo: $n filas nuevas en $_salida');
      }
      if (Platform.isAndroid && mounted) await _exportar(_salida);
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      proveedor.cerrar();
      if (mounted) setState(() => _corriendo = false);
    }
  }

  Future<void> _retrotraducir() async {
    if (_entrada == null) {
      setState(() => _estado = 'Primero traducí un archivo');
      return;
    }
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) return;
    final proveedor = ProveedorOpenAI(cfg);
    final traductor = TraductorDataset(proveedor);
    setState(() {
      _corriendo = true;
      _estado = 'Retrotraduciendo 10 muestras…';
    });
    try {
      final r = await traductor.retrotraducir(
          rutaEntrada: _entrada!, rutaSalida: _salida, n: 10);
      if (mounted) {
        setState(() {
          _validacion = r;
          _estado = 'Similitud media: '
              '${(r.similitudMedia * 100).toStringAsFixed(1)}%';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      proveedor.cerrar();
      if (mounted) setState(() => _corriendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _progreso;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Traducir dataset',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
          'JSONL Alpaca/Dolly → otro idioma, por tandas, con checkpoint.',
          style: TextStyle(fontSize: 12)),
      const SizedBox(height: 12),
      if (!AjustesApi.instancia.proveedor.valido) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            Icon(Icons.warning_amber_rounded,
                color: Theme.of(context).colorScheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Traducir solo funciona con IA: no tenés API configurada. '
                'Cargá endpoint, modelo y API key en Ajustes → Modelo.',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      Row(children: [
        Expanded(
          child: TextField(
            controller: _salidaCtrl,
            enabled: !_corriendo,
            decoration: const InputDecoration(
                labelText: 'Guardar en (destino)',
                helperText: 'Checkpoint: reanuda por este archivo',
                border: OutlineInputBorder(),
                isDense: true),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: Platform.isAndroid
              ? 'En Android se exporta al final'
              : 'Elegir archivo de destino',
          onPressed: _corriendo || Platform.isAndroid ? null : _elegirSalida,
          icon: const Icon(Icons.save_alt_rounded),
        ),
      ]),
      if (Platform.isAndroid)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
              'Android: se traduce al almacenamiento interno de la app de a '
              'poco (reanuda) y al terminar se exporta al destino que elijas.',
              style: TextStyle(fontSize: 11)),
        ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _corriendo ? null : _traducir,
          icon: const Icon(Icons.translate_rounded),
          label: const Text('Elegir JSONL y traducir'),
        ),
        OutlinedButton.icon(
          onPressed: _corriendo ? null : _retrotraducir,
          icon: const Icon(Icons.compare_arrows_rounded),
          label: const Text('Validar (retrotraducción)'),
        ),
        if (_corriendo)
          OutlinedButton.icon(
            onPressed: () => setState(() => _cancelar = true),
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Cancelar'),
          ),
      ]),
      if (_corriendo) ...[
        const SizedBox(height: 12),
        LinearProgressIndicator(value: p?.fraccion),
        if (p != null)
          Text('${p.hechas}/${p.total} filas',
              style: const TextStyle(fontSize: 11)),
      ],
      const SizedBox(height: 8),
      Text(_estado, style: const TextStyle(fontSize: 12)),
      if (_validacion != null) ...[
        const SizedBox(height: 8),
        for (final m in _validacion!.muestras)
          Text('muestra ${m.indice}: ${(m.puntaje * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
      ],
    ]);
  }
}
