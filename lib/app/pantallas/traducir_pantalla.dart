import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dataset/modelo.dart';
import '../../dataset/repositorio.dart';
import '../../translate/proveedor_openai.dart';
import '../../translate/traductor_dataset.dart';
import '../ajustes_api.dart';
import '../widgets/barra_superior.dart';
import '../widgets/comunes.dart';

/// Traducir según guia_traducir: título grande, selector Desde/A con
/// intercambio, paneles Origen/Destino con las filas reales del archivo
/// elegido y tarjeta de progreso con %. Sin archivo o sin API se muestra
/// el estado honesto (paneles vacíos, 0%), nunca filas de ejemplo.
/// La pausa es real: el traductor espera entre filas sin perder el
/// checkpoint.
class TraducirPantalla extends StatefulWidget {
  /// En escritorio las pestanas/acciones de la ventana van en la
  /// barra superior a lo largo (ver [TraducirPantallaState.encabezado]).
  final bool encabezadoExterno;
  const TraducirPantalla({super.key, this.encabezadoExterno = false});

  @override
  State<TraducirPantalla> createState() => TraducirPantallaState();
}

class TraducirPantallaState extends State<TraducirPantalla> {
  final cambios = ValueNotifier<int>(0);
  final _scroll = ScrollController();
  int _pestana = 0;

  void _irA(int i, double offset) {
    setState(() => _pestana = i);
    cambios.value++;
    if (_scroll.hasClients) {
      _scroll.animateTo(
          offset.clamp(0, _scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut);
    }
  }

  Widget encabezado(BuildContext context) => BarraSuperiorSeccion(
        seccion: 'Traducir',
        pestanas: [
          ('Traducción simple', _pestana == 0, () => _irA(0, 0)),
          ('Dataset JSONL', _pestana == 1, () => _irA(1, 620)),
          ('Validación', _pestana == 2, () => _irA(2, 1050)),
        ],
      );

  static const _azul = Color(0xFF2B5CFF);
  static const _idiomas = {
    'en': 'Inglés',
    'es': 'Español',
    'pt': 'Portugués',
    'fr': 'Francés',
    'de': 'Alemán',
    'it': 'Italiano',
  };

  String? _entrada;
  bool _corriendo = false;
  bool _cancelar = false;
  bool _pausado = false;
  ProgresoTraduccion? _progreso;
  ResultadoValidacion? _validacion;
  String _estado = 'Elegí un JSONL y traducí (checkpoint: reanuda solo)';

  // Vista previa real: primeras filas del origen y de lo ya traducido.
  List<String> _previaOrigen = const [];
  List<String> _previaDestino = const [];
  int _totalOrigen = 0;
  bool _refrescandoDestino = false;

  // Velocidad/ETA reales, medidos desde el primer progreso de la corrida.
  DateTime? _inicioCorrida;
  int _hechasAlInicio = 0;

  /// Destino editable: por defecto junto al de entrada con sufijo del
  /// idioma. Se puede cambiar, pero el checkpoint reanuda por este path:
  /// si se cambia, empieza un archivo nuevo.
  final _salidaCtrl = TextEditingController();

  // Traducción simple: escribís de un lado, sale del otro.
  final _textoSimple = TextEditingController();
  final _resultadoSimple = TextEditingController();
  bool _traduciendoSimple = false;
  String _errorSimple = '';

  String get _salida => _salidaCtrl.text.trim();
  String get _origen => _idiomas.containsKey(AjustesApi.instancia.idiomaOrigen)
      ? AjustesApi.instancia.idiomaOrigen
      : 'en';
  String get _destino =>
      _idiomas.containsKey(AjustesApi.instancia.idiomaDestino)
          ? AjustesApi.instancia.idiomaDestino
          : 'es';

  @override
  void dispose() {
    _salidaCtrl.dispose();
    _textoSimple.dispose();
    _resultadoSimple.dispose();
    super.dispose();
  }

  void _cambiarIdiomas({String? origen, String? destino}) {
    setState(() {
      if (origen != null) AjustesApi.instancia.idiomaOrigen = origen;
      if (destino != null) AjustesApi.instancia.idiomaDestino = destino;
    });
    AjustesApi.instancia.guardar();
  }

  String _textoFila(FilaDataset f) {
    if (f.isChat) {
      return f.messages
          .map((m) => '${m['content'] ?? ''}')
          .where((t) => t.trim().isNotEmpty)
          .join(' · ');
    }
    return [f.instruccion, f.entrada, f.salida]
        .where((t) => t.trim().isNotEmpty)
        .join(' · ');
  }

  Future<void> _cargarPreviaOrigen(String ruta) async {
    final filas = await RepositorioDataset.leer(ruta);
    if (!mounted) return;
    setState(() {
      _totalOrigen = filas.length;
      _previaOrigen = filas.take(5).map(_textoFila).toList();
    });
  }

  Future<void> _cargarPreviaDestino() async {
    if (_refrescandoDestino || _salida.isEmpty) return;
    _refrescandoDestino = true;
    try {
      final filas = await RepositorioDataset.leer(_salida);
      if (!mounted) return;
      setState(() => _previaDestino = filas.take(5).map(_textoFila).toList());
    } finally {
      _refrescandoDestino = false;
    }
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
    _entrada = r;
    await _cargarPreviaOrigen(r);
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) {
      setState(() => _estado =
          'Configurá la API key y el modelo de tu proveedor en Ajustes');
      return;
    }
    // Default destination: next to the input, with the target language
    // suffix. The user can change it below before translating.
    if (_salidaCtrl.text.trim().isEmpty) {
      _salidaCtrl.text = Platform.isAndroid
          ? '${await carpetaSoporte()}/traduccion_${nombreBase(r)}'
          : conSufijo(r, '_$_destino');
    }
    await _cargarPreviaDestino();
    final proveedor = ProveedorOpenAI(cfg);
    final traductor = TraductorDataset(proveedor);
    setState(() {
      _corriendo = true;
      _cancelar = false;
      _pausado = false;
      _progreso = null;
      _validacion = null;
      _inicioCorrida = null;
      _estado = 'Traduciendo…';
    });
    try {
      final n = await traductor.ejecutar(
        rutaEntrada: r,
        rutaSalida: _salida,
        idiomaOrigen: _idiomas[_origen]!.toLowerCase(),
        idiomaDestino: _destino == 'es'
            ? 'español neutro'
            : _idiomas[_destino]!.toLowerCase(),
        codigoDestino: _destino,
        progreso: (p) {
          if (!mounted) return;
          _inicioCorrida ??= DateTime.now();
          if (_progreso == null) _hechasAlInicio = p.hechas - 1;
          setState(() => _progreso = p);
          if (p.hechas <= 5 || p.hechas % 10 == 0) _cargarPreviaDestino();
        },
        cancelado: () => _cancelar,
        pausado: () => _pausado,
      );
      await _cargarPreviaDestino();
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
      if (mounted) {
        setState(() {
          _corriendo = false;
          _pausado = false;
        });
      }
    }
  }

  /// Chat simple de traducción: mismo Desde/A y modelo activo que
  /// el dataset; ProveedorOpenAI ya reintenta sin temperature ante
  /// el 400 de savant/subq.
  Future<void> _traducirSimple() async {
    final texto = _textoSimple.text.trim();
    if (texto.isEmpty) {
      setState(() => _errorSimple = 'Escribí algo para traducir.');
      return;
    }
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) {
      setState(() => _errorSimple =
          'No hay modelo válido: cargá endpoint, modelo y API key en '
          'Ajustes, o elegí el modelo en Generar → Crear.');
      return;
    }
    final proveedor = ProveedorOpenAI(cfg);
    setState(() {
      _traduciendoSimple = true;
      _errorSimple = '';
    });
    try {
      final destino = _destino == 'es'
          ? 'español neutro'
          : _idiomas[_destino]!.toLowerCase();
      final r = await proveedor.conversar([
        {
          'role': 'system',
          'content': 'Traducí el texto del usuario de '
              '${_idiomas[_origen]!.toLowerCase()} a $destino. '
              'Respondé solo con la traducción, sin explicaciones.',
        },
        {'role': 'user', 'content': texto},
      ], temperatura: 0.2);
      if (mounted) setState(() => _resultadoSimple.text = r.trim());
    } catch (e) {
      if (mounted) setState(() => _errorSimple = 'ERROR traduciendo: $e');
    } finally {
      proveedor.cerrar();
      if (mounted) setState(() => _traduciendoSimple = false);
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
        rutaEntrada: _entrada!,
        rutaSalida: _salida,
        n: 10,
        idiomaOrigen: _idiomas[_origen]!.toLowerCase(),
        idiomaDestino: _idiomas[_destino]!.toLowerCase(),
        codigoOrigen: _origen,
      );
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

  String get _detalleProgreso {
    final p = _progreso;
    if (p == null) {
      return _totalOrigen == 0
          ? '0 / 0 completados'
          : '0 / $_totalOrigen completados';
    }
    var detalle = '${p.hechas} / ${p.total} completados';
    final inicio = _inicioCorrida;
    if (inicio != null && p.hechas > _hechasAlInicio) {
      final segundos = DateTime.now().difference(inicio).inMilliseconds / 1000;
      if (segundos > 0) {
        final vel = (p.hechas - _hechasAlInicio) / segundos;
        detalle += ' • Velocidad: ~${vel.toStringAsFixed(1)} fila/s';
        if (vel > 0 && p.hechas < p.total) {
          final resta = ((p.total - p.hechas) / vel).round();
          detalle +=
              ' • Tiempo estimado restante: ${resta ~/ 60} min ${resta % 60} s';
        }
      }
    }
    return detalle;
  }

  BoxDecoration _tarjeta(BuildContext context) => BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      );

  Widget _selectorIdioma(String valor, void Function(String) alCambiar) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: valor,
          isDense: true,
          items: [
            for (final e in _idiomas.entries)
              DropdownMenuItem(
                  value: e.key, child: Text('${e.value} (${e.key})')),
          ],
          onChanged: _corriendo
              ? null
              : (v) {
                  if (v != null) alCambiar(v);
                },
        ),
      ),
    );
  }

  Widget _panel({
    required IconData icono,
    required String titulo,
    required String subtitulo,
    required List<String> filas,
    required String vacio,
    required String pie,
    required bool destino,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _tarjeta(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icono, size: 20, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(titulo,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 14),
        Text(subtitulo,
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        if (filas.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(vacio,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          )
        else
          for (var i = 0; i < filas.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                    color: destino ? _azul : cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('${i + 1}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: destino ? Colors.white : cs.onSurface)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(filas[i],
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
        Text(pie, style: const TextStyle(fontSize: 13, color: _azul)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _progreso;
    final cs = Theme.of(context).colorScheme;
    final modelo = AjustesApi.instancia.perfilParaUsar.modelo.trim();
    final porcentaje = p == null ? 0 : (p.fraccion * 100).round();
    final hechas = p?.hechas ?? 0;
    return ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
        children: [
          const Text('Traducir dataset',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
              'Traduce tu conjunto de datos de forma automática, fila por fila.',
              style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
          const SizedBox(height: 16),
          if (!AjustesApi.instancia.proveedor.valido) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                Icon(Icons.warning_amber_rounded, color: cs.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Traducir solo funciona con IA: no tenés API configurada. '
                    'Cargá la API key y el modelo de tu proveedor en Ajustes.',
                    style: TextStyle(color: cs.onErrorContainer),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: _tarjeta(context),
            child: Wrap(
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Desde:  '),
                  _selectorIdioma(_origen, (v) => _cambiarIdiomas(origen: v)),
                ]),
                IconButton.filled(
                  tooltip: 'Intercambiar idiomas',
                  style: IconButton.styleFrom(backgroundColor: _azul),
                  onPressed: _corriendo
                      ? null
                      : () =>
                          _cambiarIdiomas(origen: _destino, destino: _origen),
                  icon:
                      const Icon(Icons.swap_horiz_rounded, color: Colors.white),
                ),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('A:  '),
                  _selectorIdioma(_destino, (v) => _cambiarIdiomas(destino: v)),
                ]),
                Text(
                  'Modelo: ${modelo.isEmpty ? 'sin modelo definido' : modelo}'
                  ' • Temperatura: 0.2',
                  style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Traducción simple: escribís de un lado, sale del otro,
          // con el mismo Desde/A y modelo activo de arriba.
          Container(
            padding: const EdgeInsets.all(18),
            decoration: _tarjeta(context),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.chat_bubble_outline_rounded,
                    size: 20, color: cs.onSurfaceVariant),
                const SizedBox(width: 8),
                const Text('Traducción simple',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Modelo: ${modelo.isEmpty ? 'sin modelo definido' : modelo}',
                    style:
                        TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              LayoutBuilder(builder: (context, c) {
                final izquierda = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _textoSimple,
                        enabled: !_traduciendoSimple,
                        minLines: 4,
                        maxLines: 8,
                        style: const TextStyle(fontSize: 15),
                        decoration: InputDecoration(
                          labelText:
                              'Escribí para traducir (${_idiomas[_origen]})',
                          alignLabelWithHint: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: _azul,
                            foregroundColor: Colors.white),
                        onPressed:
                            _traduciendoSimple ? null : _traducirSimple,
                        icon: const Icon(Icons.translate_rounded, size: 18),
                        label: Text(
                            _traduciendoSimple ? 'Traduciendo…' : 'Traducir'),
                      ),
                    ]);
                final derecha = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _resultadoSimple,
                        readOnly: true,
                        minLines: 4,
                        maxLines: 8,
                        style: const TextStyle(fontSize: 15),
                        decoration: InputDecoration(
                          labelText: 'Traducción (${_idiomas[_destino]})',
                          alignLabelWithHint: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _resultadoSimple.text.trim().isEmpty
                            ? null
                            : () async {
                                await Clipboard.setData(ClipboardData(
                                    text: _resultadoSimple.text));
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text('Traducción copiada')),
                                  );
                                }
                              },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copiar'),
                      ),
                    ]);
                if (c.maxWidth < 720) {
                  return Column(children: [
                    izquierda,
                    const SizedBox(height: 14),
                    derecha,
                  ]);
                }
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: izquierda),
                      const SizedBox(width: 14),
                      Expanded(child: derecha),
                    ]);
              }),
              if (_traduciendoSimple) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_errorSimple.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_errorSimple,
                    style: TextStyle(fontSize: 14, color: cs.error)),
              ],
            ]),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: _azul, foregroundColor: Colors.white),
              onPressed: _corriendo ? null : _traducir,
              icon: const Icon(Icons.translate_rounded),
              label: const Text('Elegir JSONL y traducir'),
            ),
          ),
          // La guía no trae campo destino ni retrotraducción: quedan
          // plegados acá, con el destino visible en el subtítulo, para
          // que paneles y progreso queden como en guia_traducir.
          const SizedBox(height: 10),
          Container(
            decoration: _tarjeta(context),
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              leading: const Icon(Icons.save_alt_rounded, size: 20),
              title: const Text('Archivo destino y validación',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text(
                _salida.isEmpty
                    ? 'Destino automático junto al origen · '
                        'checkpoint: reanuda solo'
                    : _salida,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _salidaCtrl,
                      enabled: !_corriendo,
                      onChanged: (_) => setState(() {}),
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
                    onPressed:
                        _corriendo || Platform.isAndroid ? null : _elegirSalida,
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
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _corriendo ? null : _retrotraducir,
                    icon: const Icon(Icons.compare_arrows_rounded),
                    label: const Text('Validar (retrotraducción)'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, c) {
            final origen = _panel(
              icono: Icons.visibility_rounded,
              titulo: 'Origen — ${_idiomas[_origen]}',
              subtitulo: 'Panel origen',
              filas: _previaOrigen,
              vacio: 'Sin archivo cargado: elegí un JSONL para ver '
                  'acá sus primeras filas.',
              pie: '${_previaOrigen.length} / $_totalOrigen filas cargadas',
              destino: false,
            );
            final destino = _panel(
              icono: Icons.auto_awesome_rounded,
              titulo: 'Destino — ${_idiomas[_destino]}',
              subtitulo: 'Panel destino',
              filas: _previaDestino,
              vacio: 'Todavía no hay filas traducidas.',
              pie: '$hechas / ${p?.total ?? _totalOrigen} traducidas'
                  '${_corriendo ? (_pausado ? ' • En pausa' : ' • En progreso…') : ''}',
              destino: true,
            );
            if (c.maxWidth < 720) {
              return Column(children: [
                origen,
                const SizedBox(height: 14),
                destino,
              ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: origen),
              const SizedBox(width: 14),
              Expanded(child: destino),
            ]);
          }),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: _tarjeta(context),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(
                  child: Text('Progreso de traducción',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                ),
                Text('$porcentaje%',
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: _azul)),
              ]),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: p?.fraccion ?? 0,
                minHeight: 6,
                color: _azul,
                borderRadius: BorderRadius.circular(999),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_detalleProgreso, style: const TextStyle(fontSize: 13)),
                  OutlinedButton.icon(
                    onPressed: _corriendo
                        ? () => setState(() {
                              _pausado = !_pausado;
                              _estado = _pausado
                                  ? 'En pausa: lo hecho quedó guardado'
                                  : 'Traduciendo…';
                            })
                        : null,
                    icon: Icon(_pausado
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded),
                    label: Text(_pausado ? 'Reanudar' : 'Pausar traducción'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: _azul, foregroundColor: Colors.white),
                    onPressed: _corriendo
                        ? () => setState(() => _cancelar = true)
                        : null,
                    icon: const Icon(Icons.power_settings_new_rounded),
                    label: const Text('Cancelar'),
                  ),
                ],
              ),
            ]),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Icon(Icons.circle,
                size: 9,
                color:
                    _corriendo ? const Color(0xFF3FA46A) : cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
                child: Text('Estado: $_estado',
                    style: const TextStyle(fontSize: 12))),
          ]),
          if (_validacion != null) ...[
            const SizedBox(height: 8),
            for (final m in _validacion!.muestras)
              Text(
                  'muestra ${m.indice}: ${(m.puntaje * 100).toStringAsFixed(1)}%',
                  style:
                      const TextStyle(fontSize: 11, fontFamily: 'monospace')),
          ],
        ]);
  }
}
