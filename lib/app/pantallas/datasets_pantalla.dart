import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../dataset/filtro.dart';
import '../../dataset/modelo.dart';
import '../../dataset/rangos_hf.dart';
import '../../dataset/repositorio.dart';
import '../ajustes_api.dart';
import '../widgets/comunes.dart';

class DatasetsPantalla extends StatefulWidget {
  const DatasetsPantalla({super.key});

  @override
  State<DatasetsPantalla> createState() => _DatasetsPantallaState();
}

class _DatasetsPantallaState extends State<DatasetsPantalla> {
  String? _ruta;
  List<FilaDataset> _filas = const [];
  String _estado = 'Abrí un JSONL/TXT o traé un bloque por rango';
  bool _ocupado = false;

  // --- Bajar por rango ---
  static const _fuentes = <String, (String, String)>{
    'Wikipedia ES': ('wikimedia/wikipedia', '20231101.es'),
    'FineWeb2-HQ (spa)': ('epfml/FineWeb2-HQ', 'spa_Latn'),
    'Spanish Tweets': ('pysentimiento/spanish-tweets', ''),
    'Personalizado': ('', ''),
  };
  String _fuente = 'Wikipedia ES';
  final _rDataset = TextEditingController(text: 'wikimedia/wikipedia');
  final _rConfig = TextEditingController(text: '20231101.es');
  final _rSplit = TextEditingController(text: 'train');
  final _rBloque = TextEditingController(text: '0');
  final _rMb = TextEditingController(text: '3');

  @override
  void dispose() {
    _rDataset.dispose();
    _rConfig.dispose();
    _rSplit.dispose();
    _rBloque.dispose();
    _rMb.dispose();
    super.dispose();
  }

  Future<void> _abrir() async {
    final r = await elegirJsonl();
    if (r == null) return;
    setState(() {
      _ocupado = true;
      _estado = 'Leyendo…';
    });
    List<FilaDataset> filas;
    try {
      filas = await RepositorioDataset.leer(r);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocupado = false;
        _estado = 'ERROR leyendo ${nombreBase(r)}: $e';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _ruta = r;
      _filas = filas;
      _ocupado = false;
      _estado = '${filas.length} filas · ${nombreBase(r)}';
    });
  }

  Future<void> _guardar(String sufijo, List<FilaDataset> filas) async {
    var destino = _ruta == null ? null : conSufijo(_ruta!, sufijo);
    if (destino == null) {
      // Filas traídas por rango: sin archivo origen, el destino lo
      // elige el usuario (nunca se guarda solo).
      if (Platform.isAndroid) {
        final texto =
            '${filas.map((f) => jsonEncode(f.toJson())).join('\n')}\n';
        final elegida = await FilePicker.platform.saveFile(
          dialogTitle: 'Guardar JSONL como…',
          fileName: 'dataset_$sufijo.jsonl',
          bytes: Uint8List.fromList(utf8.encode(texto)),
        );
        if (!mounted) return;
        setState(() => _estado = elegida == null
            ? 'Guardado cancelado: nada se escribió'
            : 'Guardado: ${filas.length} filas en el destino elegido');
        return;
      }
      destino = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar JSONL como…',
        fileName: 'dataset_$sufijo.jsonl',
      );
      if (destino == null) {
        if (mounted) {
          setState(() => _estado = 'Guardado cancelado: nada se escribió');
        }
        return;
      }
    }
    await RepositorioDataset.escribir(destino, filas);
    if (!mounted) return;
    setState(() {
      _ruta = destino;
      _filas = filas;
      _estado = 'Guardado $destino (${filas.length} filas)';
    });
  }

  /// Trae el bloque N por rango de bytes, sin bajar el dataset entero.
  Future<void> _traerRango() async {
    final bloque = int.tryParse(_rBloque.text.trim());
    final mb = double.tryParse(_rMb.text.trim().replaceAll(',', '.'));
    if (bloque == null || bloque < 0 || mb == null || mb <= 0) {
      setState(() => _estado = 'Rango inválido: bloque >= 0 y MB > 0');
      return;
    }
    final svc = ServicioRangosHf();
    setState(() {
      _ocupado = true;
      _estado = 'Trayendo bloque $bloque…';
    });
    try {
      final r = await svc.traerBloque(
        dataset: _rDataset.text,
        config: _rConfig.text,
        split: _rSplit.text,
        bloque: bloque,
        bloqueMb: mb,
        token: AjustesApi.instancia.hfToken,
        progreso: (filas, bytes, saltados) {
          if (mounted) {
            setState(() => _estado =
                'Bloque $bloque: $filas filas · ${(bytes / 1048576).toStringAsFixed(2)} MB '
                '(saltados ${(saltados / 1048576).toStringAsFixed(1)} MB)…');
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _ruta = null;
        _filas = r.filas;
        _ocupado = false;
        _estado = 'Bloque $bloque: ${r.filas.length} filas · '
            '${(r.bytes / 1048576).toStringAsFixed(2)} MB'
            '${r.agotado ? ' (fin del dataset)' : ''} · en memoria, sin guardar';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _estado = 'ERROR trayendo rango: $e';
        });
      }
    } finally {
      svc.cerrar();
    }
  }

  Future<void> _contaminacion() async {
    final filas = _filas;
    if (filas.isEmpty) return;
    final corpusRutas = await elegirVarios();
    if (corpusRutas.isEmpty) return;
    setState(() => _ocupado = true);
    final corpus = <String>[];
    for (final r in corpusRutas) {
      corpus.addAll(await RepositorioDataset.leer(r).then(
          (v) => v.map((f) => f.texto).toList()));
    }
    final r = FiltroDataset.contaminacion(filas, corpus);
    setState(() => _ocupado = false);
    await _guardar('limpio',
        r.limpias); // guarda y actualiza el estado
    if (!mounted) return;
    setState(() => _estado =
        '${r.quitadas} filas contaminadas quitadas · ${r.limpias.length} quedan');
  }

  @override
  Widget build(BuildContext context) {
    final st = FiltroDataset.estadisticas(_filas);
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Datasets',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Bajar por rango',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                    'Pide un bloque de MB del dataset en streaming, sin '
                    'bajarlo entero. El bloque 0 es el primer tramo; el N '
                    'saltea los N anteriores.',
                    style: TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                DropdownButton<String>(
                  value: _fuente,
                  isExpanded: true,
                  items: [
                    for (final nombre in _fuentes.keys)
                      DropdownMenuItem(value: nombre, child: Text(nombre)),
                  ],
                  onChanged: _ocupado
                      ? null
                      : (v) {
                          if (v == null) return;
                          final (ds, cfg) = _fuentes[v]!;
                          setState(() {
                            _fuente = v;
                            _rDataset.text = ds;
                            _rConfig.text = cfg;
                          });
                        },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _rDataset,
                  enabled: !_ocupado,
                  decoration: const InputDecoration(
                      labelText: 'Dataset (owner/nombre)',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _rConfig,
                      enabled: !_ocupado,
                      decoration: const InputDecoration(
                          labelText: 'Config (vacío = default)',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _rSplit,
                      enabled: !_ocupado,
                      decoration: const InputDecoration(
                          labelText: 'Split',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _rBloque,
                      enabled: !_ocupado,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Bloque N',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _rMb,
                      enabled: !_ocupado,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'MB por bloque',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _ocupado ? null : _traerRango,
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Traer bloque'),
                ),
              ]),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _ocupado ? null : _abrir,
          icon: const Icon(Icons.folder_open_rounded),
          label: const Text('Abrir archivo'),
        ),
        OutlinedButton.icon(
          onPressed: _filas.isEmpty ? null : () => _guardar('limpio', FiltroDataset.limpiar(_filas)),
          icon: const Icon(Icons.cleaning_services_rounded),
          label: const Text('Quitar vacías/duplicadas'),
        ),
        OutlinedButton.icon(
          onPressed: _filas.isEmpty || _ocupado ? null : _contaminacion,
          icon: const Icon(Icons.filter_alt_off_rounded),
          label: const Text('Filtrar contaminación'),
        ),
      ]),
      const SizedBox(height: 12),
      if (_filas.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 16, runSpacing: 4, children: [
              for (final e in st.entries)
                Text('${e.key}: ${e.value}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ]),
          ),
        ),
      if (_ocupado) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(_estado, style: const TextStyle(fontSize: 12)),
      ),
      for (final f in _filas.take(20))
        ListTile(
          dense: true,
          title: Text(
              f.instruccion.isEmpty ? f.salida : f.instruccion,
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          subtitle: Text(f.salida, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
    ]);
  }
}
