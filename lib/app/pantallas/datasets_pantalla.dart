import 'package:flutter/material.dart';

import '../../dataset/filtro.dart';
import '../../dataset/modelo.dart';
import '../../dataset/repositorio.dart';
import '../widgets/comunes.dart';

class DatasetsPantalla extends StatefulWidget {
  const DatasetsPantalla({super.key});

  @override
  State<DatasetsPantalla> createState() => _DatasetsPantallaState();
}

class _DatasetsPantallaState extends State<DatasetsPantalla> {
  String? _ruta;
  List<FilaDataset> _filas = const [];
  String _estado = 'Abrí un JSONL para empezar';
  bool _ocupado = false;

  Future<void> _abrir() async {
    final r = await elegirJsonl();
    if (r == null) return;
    setState(() {
      _ocupado = true;
      _estado = 'Leyendo…';
    });
    final filas = await RepositorioDataset.leer(r);
    if (!mounted) return;
    setState(() {
      _ruta = r;
      _filas = filas;
      _ocupado = false;
      _estado = '${filas.length} filas · ${nombreBase(r)}';
    });
  }

  Future<void> _guardar(String sufijo, List<FilaDataset> filas) async {
    final ruta = _ruta;
    if (ruta == null) return;
    final destino = conSufijo(ruta, sufijo);
    await RepositorioDataset.escribir(destino, filas);
    if (!mounted) return;
    setState(() {
      _filas = filas;
      _estado = 'Guardado $destino (${filas.length} filas)';
    });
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
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _ocupado ? null : _abrir,
          icon: const Icon(Icons.folder_open_rounded),
          label: const Text('Abrir JSONL'),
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
          title: Text(f.instruccion, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(f.salida, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
    ]);
  }
}
