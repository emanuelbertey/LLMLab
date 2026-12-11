import 'package:flutter/material.dart';

import '../../dataset/repositorio.dart';
import '../../validate/validador.dart';
import '../widgets/comunes.dart';

class ValidarPantalla extends StatefulWidget {
  const ValidarPantalla({super.key});

  @override
  State<ValidarPantalla> createState() => _ValidarPantallaState();
}

class _ValidarPantallaState extends State<ValidarPantalla> {
  String _idioma = 'es';
  ResumenValidacion? _resumen;
  String _estado = 'Abrí un JSONL para validarlo';

  Future<void> _validar() async {
    final r = await elegirJsonl();
    if (r == null) return;
    setState(() => _estado = 'Validando…');
    final filas = await RepositorioDataset.leer(r);
    final resumen = ValidadorDataset.validar(filas, idiomaEsperado: _idioma);
    if (!mounted) return;
    setState(() {
      _resumen = resumen;
      _estado = '${filas.length} filas · ${resumen.errores} errores · '
          '${resumen.avisos} avisos';
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _resumen;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Validar',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Row(children: [
        const Text('Idioma esperado: '),
        DropdownButton<String>(
          value: _idioma,
          items: const [
            DropdownMenuItem(value: 'es', child: Text('español')),
            DropdownMenuItem(value: 'en', child: Text('inglés')),
            DropdownMenuItem(value: 'pt', child: Text('portugués')),
            DropdownMenuItem(value: 'fr', child: Text('francés')),
            DropdownMenuItem(value: 'de', child: Text('alemán')),
          ],
          onChanged: (v) => setState(() => _idioma = v ?? 'es'),
        ),
      ]),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: _validar,
        icon: const Icon(Icons.fact_check_rounded),
        label: const Text('Elegir JSONL y validar'),
      ),
      const SizedBox(height: 8),
      Text(_estado, style: const TextStyle(fontSize: 12)),
      if (r != null) ...[
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 16, runSpacing: 4, children: [
              Text('total: ${r.total}'),
              Text('errores: ${r.errores}'),
              Text('avisos: ${r.avisos}'),
              for (final e in r.idiomas.entries) Text('${e.key}: ${e.value}'),
            ]),
          ),
        ),
        for (final i in r.incidencias.take(100))
          ListTile(
            dense: true,
            leading: Icon(
              i.severidad == Severidad.error
                  ? Icons.error_rounded
                  : Icons.warning_amber_rounded,
              size: 18,
              color: i.severidad == Severidad.error ? Colors.red : Colors.orange,
            ),
            title: Text('Fila ${i.fila}: ${i.mensaje}',
                style: const TextStyle(fontSize: 12)),
          ),
      ],
    ]);
  }
}
