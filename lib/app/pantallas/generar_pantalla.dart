import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../dataset/generador.dart';
import '../../dataset/modelo.dart';
import '../../dataset/repositorio.dart';
import '../../translate/proveedor_openai.dart';
import '../ajustes_api.dart';

/// Generación sintética definida por el usuario: plantillas, listas y
/// prompt se editan en esta pantalla. Generar deja las filas **en
/// memoria**; nada se escribe hasta tocar "Guardar como JSONL..." y
/// elegir el archivo.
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
  String _estado = 'Genera en memoria. Nada se guarda solo.';

  final _premisas =
      TextEditingController(text: GeneradorHistorias.semillas.join('\n'));
  final _personajes =
      TextEditingController(text: GeneradorHistorias.personajes.join('\n'));
  final _lugares =
      TextEditingController(text: GeneradorHistorias.lugares.join('\n'));
  final _instruccion =
      TextEditingController(text: GeneradorHistorias.instruccionDefecto);
  final _entrada =
      TextEditingController(text: GeneradorHistorias.entradaDefecto);
  final _salida =
      TextEditingController(text: GeneradorHistorias.salidaDefecto);
  final _prompt =
      TextEditingController(text: GeneradorHistorias.promptDefecto);

  @override
  void dispose() {
    _premisas.dispose();
    _personajes.dispose();
    _lugares.dispose();
    _instruccion.dispose();
    _entrada.dispose();
    _salida.dispose();
    _prompt.dispose();
    super.dispose();
  }

  static List<String> _lineas(String texto) => texto
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  Future<void> _generar() async {
    if (_instruccion.text.trim().isEmpty) {
      setState(() => _estado = 'La plantilla de instrucción está vacía');
      return;
    }
    if (_usarModelo && _prompt.text.trim().isEmpty) {
      setState(() => _estado = 'El prompt está vacío');
      return;
    }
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
    final premisas = _lineas(_premisas.text);
    final pers = _lineas(_personajes.text);
    final lugs = _lineas(_lugares.text);
    setState(() {
      _corriendo = true;
      _generadas = const [];
      _estado = 'Generando…';
    });
    try {
      final filas = _usarModelo
          ? await gen.conModelo(
              cantidad: _cantidad,
              listaPremisas: premisas,
              listaPersonajes: pers,
              listaLugares: lugs,
              plantillaPrompt: _prompt.text.trim(),
              plantillaInstruccion: _instruccion.text.trim(),
              plantillaEntrada: _entrada.text.trim(),
              progreso: (h, t) {
                if (mounted) setState(() => _estado = 'Generando $h/$t…');
              })
          : gen.porPlantilla(
              max: _cantidad,
              listaPremisas: premisas,
              listaPersonajes: pers,
              listaLugares: lugs,
              plantillaInstruccion: _instruccion.text.trim(),
              plantillaEntrada: _entrada.text.trim(),
              plantillaSalida: _salida.text.trim(),
            );
      if (mounted) {
        setState(() {
          _generadas = filas;
          _estado = 'Generadas ${filas.length} en memoria (sin guardar). '
              'Tocá "Guardar como JSONL…" para escribirlas donde elijas.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _estado = 'ERROR: $e');
    } finally {
      proveedor?.cerrar();
      if (mounted) setState(() => _corriendo = false);
    }
  }

  /// Guardado explícito: el usuario elige destino. En Android el
  /// selector entrega un destino SAF y hay que pasarle los bytes; en
  /// escritorio devuelve la ruta y se escribe con el repositorio.
  Future<void> _guardarComo() async {
    if (_generadas.isEmpty || _corriendo) return;
    String? ruta;
    if (Platform.isAndroid) {
      final texto =
          '${_generadas.map((f) => jsonEncode(f.toJson())).join('\n')}\n';
      ruta = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar JSONL como…',
        fileName: 'generado.jsonl',
        bytes: Uint8List.fromList(utf8.encode(texto)),
      );
    } else {
      ruta = await FilePicker.platform.saveFile(
        dialogTitle: 'Guardar JSONL como…',
        fileName: 'generado.jsonl',
      );
      if (ruta != null) await RepositorioDataset.escribir(ruta, _generadas);
    }
    if (!mounted) return;
    setState(() => _estado = ruta == null
        ? 'Guardado cancelado: no se escribió nada.'
        : 'Guardado: ${_generadas.length} filas'
            '${Platform.isAndroid ? '' : ' → $ruta'}');
  }

  Widget _campo(String etiqueta, TextEditingController c,
      {int? minLineas, int? maxLineas, String? ayuda}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: c,
        enabled: !_corriendo,
        minLines: minLineas,
        maxLines: maxLineas,
        decoration: InputDecoration(
          labelText: etiqueta,
          alignLabelWithHint: true,
          helperText: ayuda,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Generar datos sintéticos',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
          'Tu prompt, tus plantillas, tus listas. Generar NO guarda '
          'nada: el archivo lo elegís vos con "Guardar como JSONL…".',
          style: TextStyle(fontSize: 12)),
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
        subtitle: const Text('Si no, combina tus listas con tus plantillas'),
      ),
      const Divider(height: 24),
      const Text('Tus datos para combinar (una por línea)',
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      _campo('Premisas', _premisas,
          minLineas: 3, maxLineas: null, ayuda: 'Vacío = ejemplos'),
      _campo('Personajes', _personajes,
          minLineas: 3, maxLineas: null, ayuda: 'Vacío = ejemplos'),
      _campo('Lugares', _lugares,
          minLineas: 3, maxLineas: null, ayuda: 'Vacío = ejemplos'),
      const Divider(height: 24),
      const Text('Tu parseo (plantillas)',
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
          'Variables: {premisa} {personaje} {lugar} {largas} {i}',
          style: TextStyle(fontSize: 12)),
      const SizedBox(height: 8),
      _campo('Instrucción (instruction)', _instruccion, maxLineas: 3),
      _campo('Entrada (input)', _entrada, maxLineas: 3),
      if (_usarModelo)
        _campo('Prompt — tu pregunta al modelo', _prompt,
            minLineas: 3, maxLineas: null)
      else
        _campo('Salida (output)', _salida, maxLineas: 4),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _corriendo ? null : _generar,
          icon: const Icon(Icons.auto_stories_rounded),
          label: const Text('Generar en memoria'),
        ),
        OutlinedButton.icon(
          onPressed: (_corriendo || _generadas.isEmpty) ? null : _guardarComo,
          icon: const Icon(Icons.save_alt_rounded),
          label: const Text('Guardar como JSONL…'),
        ),
      ]),
      const SizedBox(height: 8),
      if (_corriendo) const LinearProgressIndicator(),
      Text(_estado, style: const TextStyle(fontSize: 12)),
      if (_generadas.length > 20) ...[
        const SizedBox(height: 8),
        Text('Mostrando 20 de ${_generadas.length} (el guardado lleva todas)',
            style: const TextStyle(fontSize: 12)),
      ],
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
