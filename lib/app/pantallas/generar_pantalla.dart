import 'package:flutter/material.dart';

import '../../dataset/generador.dart';
import '../../dataset/modelo.dart';
import '../../dataset/repositorio.dart';
import '../../translate/proveedor_openai.dart';
import '../ajustes_api.dart';
import '../widgets/comunes.dart';

class GenerarPantalla extends StatefulWidget {
  const GenerarPantalla({super.key});

  @override
  State<GenerarPantalla> createState() => _GenerarPantallaState();
}

class _GenerarPantallaState extends State<GenerarPantalla> {
  int _cantidad = 60;
  bool _usarModelo = false;
  bool _corriendo = false;
  List<FilaDataset> _generadas = const [];
  String _estado = 'Genera cuentos/historias sintéticas';

  Future<void> _generar() async {
    ProveedorOpenAI? proveedor;
    if (_usarModelo) {
      final cfg = AjustesApi.instancia.proveedor;
      if (!cfg.valido) {
        setState(() => _estado = 'Configurá endpoint, modelo y API key en Ajustes');
        return;
      }
      proveedor = ProveedorOpenAI(cfg);
    }
    final gen = GeneradorHistorias(proveedor: proveedor);
    setState(() {
      _corriendo = true;
      _estado = 'Generando…';
    });
    try {
      final filas = _usarModelo
          ? await gen.conModelo(
              cantidad: _cantidad,
              progreso: (h, t) {
                if (mounted) setState(() => _estado = 'Generando $h/$t…');
              })
          : gen.porPlantilla(max: _cantidad);
      final ruta = '${await carpetaSoporte()}/generado_'
          '${DateTime.now().millisecondsSinceEpoch}.jsonl';
      await RepositorioDataset.escribir(ruta, filas);
      if (mounted) {
        setState(() {
          _generadas = filas;
          _estado = 'Generadas ${filas.length} → $ruta';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      proveedor?.cerrar();
      if (mounted) setState(() => _corriendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Generar datos sintéticos',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text('Cantidad: $_cantidad'),
      Slider(
        value: _cantidad.toDouble(),
        min: 5,
        max: 500,
        divisions: 99,
        onChanged: _corriendo
            ? null
            : (v) => setState(() => _cantidad = v.round()),
      ),
      SwitchListTile(
        value: _usarModelo,
        onChanged: _corriendo ? null : (v) => setState(() => _usarModelo = v),
        title: const Text('Usar modelo (API)'),
        subtitle: const Text('Si no, usa plantillas combinatorias'),
      ),
      FilledButton.icon(
        onPressed: _corriendo ? null : _generar,
        icon: const Icon(Icons.auto_stories_rounded),
        label: const Text('Generar historias'),
      ),
      const SizedBox(height: 8),
      if (_corriendo) const LinearProgressIndicator(),
      Text(_estado, style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 8),
      for (final f in _generadas.take(20))
        ListTile(
          dense: true,
          title: Text(f.instruccion, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(f.salida, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
    ]);
  }
}
