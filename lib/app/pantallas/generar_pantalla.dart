import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../dataset/ejemplos_generacion.dart';
import '../../dataset/generador.dart';
import '../../dataset/modelo.dart';
import '../../dataset/parseo_flujo.dart';
import '../../dataset/repositorio.dart';
import '../../translate/proveedor_openai.dart';
import '../ajustes_api.dart';

/// Generación sintética por pestañas:
/// - **Crear**: tus listas, plantillas y prompt (sin modelo o con API).
/// - **Ejemplos**: presets especializados que cargan la pestaña Crear.
/// - **Vista previa**: lo generado en memoria, antes de guardar.
/// Nada se escribe hasta "Guardar como JSONL..." con destino elegido.
class GenerarPantalla extends StatefulWidget {
  const GenerarPantalla({super.key});

  @override
  State<GenerarPantalla> createState() => _GenerarPantallaState();
}

class _GenerarPantallaState extends State<GenerarPantalla>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  int _cantidad = 60;
  bool _usarModelo = false;
  bool _parseoJson = false;
  bool _corriendo = false;
  List<FilaDataset> _generadas = const [];
  String _estado = 'Genera en memoria. Nada se guarda solo.';

  final _premisas =
      TextEditingController(text: premisasEjemplo.join('\n'));
  final _personajes =
      TextEditingController(text: personajesEjemplo.join('\n'));
  final _lugares =
      TextEditingController(text: lugaresEjemplo.join('\n'));
  final _instruccion =
      TextEditingController(text: instruccionDefecto);
  final _entrada =
      TextEditingController(text: entradaDefecto);
  final _salida =
      TextEditingController(text: salidaDefecto);
  final _prompt =
      TextEditingController(text: promptDefecto);
  // Parseo JSON: un bloque de entrada (variables) y otro de flujo.
  final _entradaJson = TextEditingController(text: '''
{
  "premisa": "Encontró una carta que no debía leer.",
  "personaje": "Mara",
  "lugar": "un pueblo junto al mar",
  "largas": 150
}''');
  final _flujoJson = TextEditingController(text: '''
{
  "instruction": "Escribe un cuento corto sobre: {premisa}",
  "input": "Personaje: {personaje}. Lugar: {lugar}.",
  "output": "{personaje} llegó a {lugar}. {premisa} Al final, todo cambiaría."
}''');

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _premisas.dispose();
    _personajes.dispose();
    _lugares.dispose();
    _instruccion.dispose();
    _entrada.dispose();
    _salida.dispose();
    _prompt.dispose();
    _entradaJson.dispose();
    _flujoJson.dispose();
    super.dispose();
  }

  static List<String> _lineas(String texto) => texto
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  void _usarEjemplo(EjemploGeneracion e) {
    setState(() {
      _premisas.text = e.premisas.join('\n');
      _personajes.text = e.personajes.join('\n');
      _lugares.text = e.lugares.join('\n');
      _instruccion.text = e.instruccion;
      _entrada.text = e.entrada;
      _salida.text = e.salida;
      _prompt.text = e.prompt;
      _estado = 'Ejemplo cargado: ${e.nombre}. Editá lo que quieras en Crear.';
    });
    _tabs.animateTo(0);
  }

  /// Modo parseo JSON: variables de la entrada, cruzadas con las
  /// listas si las hay; cada fila sale de expandir el flujo.
  /// Con modelo, el prompt se expande igual y su texto pisa el output.
  Future<List<FilaDataset>> _filasDesdeFlujo(ProveedorOpenAI? proveedor) async {
    final entrada = ParseoFlujo.parsearEntrada(_entradaJson.text);
    final flujo = _flujoJson.text.trim();
    if (flujo.isEmpty) throw const FormatException('flujo JSON vacío');
    final premisas = _lineas(_premisas.text);
    final pers = _lineas(_personajes.text);
    final lugs = _lineas(_lugares.text);

    Map<String, Object?> varsPara(int i, String? premisa, String? personaje,
        String? lugar) {
      final vars = Map<String, Object?>.from(entrada);
      if (premisa != null) vars['premisa'] = premisa;
      if (personaje != null) vars['personaje'] = personaje;
      if (lugar != null) vars['lugar'] = lugar;
      vars['i'] = i;
      vars['largas'] = entrada['largas'] ?? 150;
      return vars;
    }

    if (_usarModelo) {
      final out = <FilaDataset>[];
      for (var i = 0; i < _cantidad; i++) {
        final vars = varsPara(
          i,
          premisas.isEmpty ? null : premisas[i % premisas.length],
          pers.isEmpty ? null : pers[i % pers.length],
          lugs.isEmpty ? null : lugs[i % lugs.length],
        );
        final prompt = ParseoFlujo.expandir(_prompt.text.trim(), vars);
        final texto = await proveedor!.completar(prompt, temperatura: 0.8);
        out.add(ParseoFlujo.desdeFlujo(vars, flujo, salida: texto.trim()));
        if (mounted) setState(() => _estado = 'Generando ${i + 1}/$_cantidad…');
      }
      return out;
    }

    final combos = <({String? premisa, String? personaje, String? lugar})>[];
    final ps = premisas.isEmpty ? <String?>[null] : premisas;
    final pe = pers.isEmpty ? <String?>[null] : pers;
    final lu = lugs.isEmpty ? <String?>[null] : lugs;
    for (final l in lu) {
      for (final p in pe) {
        for (final s in ps) {
          combos.add((premisa: s, personaje: p, lugar: l));
        }
      }
    }
    final out = <FilaDataset>[];
    for (var i = 0; i < combos.length && i < _cantidad; i++) {
      final c = combos[i];
      out.add(ParseoFlujo.desdeFlujo(
          varsPara(i, c.premisa, c.personaje, c.lugar), flujo));
    }
    return out;
  }

  Future<void> _generar() async {
    if (!_parseoJson && _instruccion.text.trim().isEmpty) {
      setState(() => _estado = 'La plantilla de instrucción está vacía');
      return;
    }
    if (!_parseoJson && _usarModelo && _prompt.text.trim().isEmpty) {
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
      final filas = _parseoJson
          ? await _filasDesdeFlujo(proveedor)
          : _usarModelo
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
        _tabs.animateTo(2);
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
      {int? minLineas, int? maxLineas, String? ayuda, bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: c,
        enabled: !_corriendo,
        style: mono ? const TextStyle(fontFamily: 'monospace', fontSize: 12) : null,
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

  Widget _tabCrear() {
    return ListView(padding: const EdgeInsets.all(16), children: [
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
      SwitchListTile(
        value: _parseoJson,
        onChanged: _corriendo ? null : (v) => setState(() => _parseoJson = v),
        title: const Text('Parseo JSON: entrada → flujo'),
        subtitle: const Text(
            'Un bloque con las variables (JSON) y otro con el JSON de salida por fila'),
      ),
      if (_parseoJson) ...[
        const Divider(height: 24),
        const Text('Entrada → flujo (JSON)',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        _campo('Entrada (objeto JSON de variables)', _entradaJson,
            minLineas: 5,
            maxLineas: null,
            mono: true,
            ayuda: 'Claves = variables {clave} para el flujo y el prompt'),
        _campo('Flujo (JSON por fila)', _flujoJson,
            minLineas: 6,
            maxLineas: null,
            mono: true,
            ayuda: 'instruction/input/output con {variables}; campos extra se conservan'),
        if (_usarModelo)
          _campo('Prompt — tu pregunta al modelo', _prompt,
              minLineas: 3, maxLineas: null, mono: true),
      ],
      if (!_parseoJson) ...[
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
      ],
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
    ]);
  }

  Widget _tabEjemplos() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text(
          'Presets especializados: tocá uno y se carga en Crear, '
          'listo para editar a tu gusto.',
          style: TextStyle(fontSize: 12)),
      const SizedBox(height: 12),
      for (final e in ejemplosGeneracion)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.nombre,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(e.descripcion, style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 4),
                  Text('Ej.: ${e.premisas.take(2).join(' · ')}',
                      style: const TextStyle(fontSize: 11),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: _corriendo ? null : () => _usarEjemplo(e),
                    icon: const Icon(Icons.lightbulb_outline_rounded),
                    label: const Text('Usar este ejemplo'),
                  ),
                ]),
          ),
        ),
    ]);
  }

  Widget _tabVista() {
    if (_generadas.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
              'Todavía nada generado.\nUsá la pestaña Crear (o un Ejemplo) y tocá Generar en memoria.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('${_generadas.length} filas en memoria (sin guardar todavía)',
          style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      for (final f in _generadas.take(50))
        ListTile(
          dense: true,
          title:
              Text(f.instruccion, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle:
              Text(f.salida, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      if (_generadas.length > 50)
        Text('…y ${_generadas.length - 50} más (el guardado lleva todas)',
            style: const TextStyle(fontSize: 12)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Generar datos sintéticos',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text(
                  'Tu prompt, tus plantillas, tus listas. Generar NO guarda '
                  'nada: el archivo lo elegís vos.',
                  style: TextStyle(fontSize: 12)),
              if (_corriendo) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 4),
              Text(_estado, style: const TextStyle(fontSize: 12)),
            ]),
      ),
      TabBar(
        controller: _tabs,
        tabs: const [
          Tab(icon: Icon(Icons.create_rounded), text: 'Crear'),
          Tab(icon: Icon(Icons.lightbulb_rounded), text: 'Ejemplos'),
          Tab(icon: Icon(Icons.list_rounded), text: 'Vista previa'),
        ],
      ),
      Expanded(
        child: TabBarView(
          controller: _tabs,
          children: [_tabCrear(), _tabEjemplos(), _tabVista()],
        ),
      ),
    ]);
  }
}
