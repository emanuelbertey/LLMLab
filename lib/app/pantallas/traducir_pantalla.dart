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

  String get _salida =>
      _entrada == null ? '' : conSufijo(_entrada!, '_${AjustesApi.instancia.idiomaDestino}');

  Future<void> _traducir() async {
    final r = await elegirJsonl();
    if (r == null) return;
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) {
      setState(() => _estado = 'Configurá endpoint, modelo y API key en Ajustes');
      return;
    }
    _entrada = r;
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
