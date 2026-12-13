import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dataset/modelo.dart';
import '../../dataset/repositorio.dart';
import '../../translate/proveedor_openai.dart';
import '../../translate/traductor_dataset.dart';
import '../ajustes_api.dart';
import '../i18n.dart';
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
        seccion: t('traducir.titulo_seccion'),
        pestanas: [
          (t('traducir.tab_simple'), _pestana == 0, () => _irA(0, 0)),
          (t('traducir.tab_dataset'), _pestana == 1, () => _irA(1, 620)),
          (t('traducir.tab_validacion'), _pestana == 2,
              () => _irA(2, 1050)),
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

  /// Nombre visible del idioma (el de [_idiomas] va al prompt, no cambia).
  String _idiomaVisible(String codigo) => switch (codigo) {
        'en' => t('traducir.idioma_en'),
        'es' => t('traducir.idioma_es'),
        'pt' => t('traducir.idioma_pt'),
        'fr' => t('traducir.idioma_fr'),
        'de' => t('traducir.idioma_de'),
        'it' => t('traducir.idioma_it'),
        _ => codigo,
      };

  String? _entrada;
  bool _corriendo = false;
  bool _cancelar = false;
  bool _pausado = false;
  ProgresoTraduccion? _progreso;
  ResultadoValidacion? _validacion;
  String? _estado;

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
      dialogTitle: t('traducir.guardar_traduccion_como'),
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
      dialogTitle: t('traducir.exportar_como'),
      fileName: nombreBase(ruta),
      bytes: bytes,
    );
    if (!mounted) return;
    setState(() => _estado = destino == null
        ? t('traducir.exportacion_cancelada')
        : t('traducir.exportado',
            {'destino': destino, 'bytes': bytes.length}));
  }

  Future<void> _traducir() async {
    final r = await elegirJsonl();
    if (r == null) return;
    _entrada = r;
    await _cargarPreviaOrigen(r);
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) {
      setState(() => _estado = t('traducir.configura_api'));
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
      _estado = t('traducir.traduciendo');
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
            ? t('traducir.cancelado_guardado')
            : t('traducir.listo_filas', {'n': n, 'salida': _salida}));
      }
      if (Platform.isAndroid && mounted) await _exportar(_salida);
    } catch (e) {
      if (mounted) {
        setState(() => _estado = t('traducir.error', {'error': e}));
      }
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
      setState(() => _errorSimple = t('traducir.escribi_algo'));
      return;
    }
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) {
      setState(() => _errorSimple = t('traducir.sin_modelo_valido'));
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
      if (mounted) {
        setState(() =>
            _errorSimple = t('traducir.error_traduciendo', {'error': e}));
      }
    } finally {
      proveedor.cerrar();
      if (mounted) setState(() => _traduciendoSimple = false);
    }
  }

  Future<void> _retrotraducir() async {
    if (_entrada == null) {
      setState(() => _estado = t('traducir.primero_traduci'));
      return;
    }
    final cfg = AjustesApi.instancia.proveedor;
    if (!cfg.valido) return;
    final proveedor = ProveedorOpenAI(cfg);
    final traductor = TraductorDataset(proveedor);
    setState(() {
      _corriendo = true;
      _estado = t('traducir.retrotraduciendo');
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
          _estado = t('traducir.similitud_media',
              {'pct': (r.similitudMedia * 100).toStringAsFixed(1)});
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _estado = t('traducir.error', {'error': e}));
      }
    } finally {
      proveedor.cerrar();
      if (mounted) setState(() => _corriendo = false);
    }
  }

  String get _detalleProgreso {
    final p = _progreso;
    if (p == null) {
      return t('traducir.completados', {'hechas': 0, 'total': _totalOrigen});
    }
    var detalle =
        t('traducir.completados', {'hechas': p.hechas, 'total': p.total});
    final inicio = _inicioCorrida;
    if (inicio != null && p.hechas > _hechasAlInicio) {
      final segundos = DateTime.now().difference(inicio).inMilliseconds / 1000;
      if (segundos > 0) {
        final vel = (p.hechas - _hechasAlInicio) / segundos;
        detalle +=
            t('traducir.velocidad', {'vel': vel.toStringAsFixed(1)});
        if (vel > 0 && p.hechas < p.total) {
          final resta = ((p.total - p.hechas) / vel).round();
          detalle += t('traducir.tiempo_restante',
              {'min': resta ~/ 60, 'seg': resta % 60});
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
                  value: e.key,
                  child: Text('${_idiomaVisible(e.key)} (${e.key})')),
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
          Text(t('traducir.titulo'),
              style:
                  const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(t('traducir.subtitulo'),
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
                    t('traducir.sin_api'),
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
                  Text(t('traducir.desde')),
                  _selectorIdioma(_origen, (v) => _cambiarIdiomas(origen: v)),
                ]),
                IconButton.filled(
                  tooltip: t('traducir.intercambiar'),
                  style: IconButton.styleFrom(backgroundColor: _azul),
                  onPressed: _corriendo
                      ? null
                      : () =>
                          _cambiarIdiomas(origen: _destino, destino: _origen),
                  icon:
                      const Icon(Icons.swap_horiz_rounded, color: Colors.white),
                ),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(t('traducir.a')),
                  _selectorIdioma(_destino, (v) => _cambiarIdiomas(destino: v)),
                ]),
                Text(
                  t('traducir.modelo_temp', {
                    'modelo':
                        modelo.isEmpty ? t('traducir.sin_modelo') : modelo,
                  }),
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
                Text(t('traducir.tab_simple'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t('traducir.modelo', {
                      'modelo':
                          modelo.isEmpty ? t('traducir.sin_modelo') : modelo,
                    }),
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
                          labelText: t('traducir.escribi_label',
                              {'idioma': _idiomaVisible(_origen)}),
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
                        label: Text(_traduciendoSimple
                            ? t('traducir.traduciendo')
                            : t('traducir.traducir_boton')),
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
                          labelText: t('traducir.traduccion_label',
                              {'idioma': _idiomaVisible(_destino)}),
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
                                    SnackBar(
                                        content:
                                            Text(t('traducir.traduccion_copiada'))),
                                  );
                                }
                              },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(t('comun.copiar')),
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
              label: Text(t('traducir.elegir_y_traducir')),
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
              title: Text(t('traducir.destino_validacion'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text(
                _salida.isEmpty ? t('traducir.destino_automatico') : _salida,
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
                      decoration: InputDecoration(
                          labelText: t('traducir.guardar_en_label'),
                          helperText: t('traducir.checkpoint_helper'),
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: Platform.isAndroid
                        ? t('traducir.android_exporta_tooltip')
                        : t('traducir.elegir_destino_tooltip'),
                    onPressed:
                        _corriendo || Platform.isAndroid ? null : _elegirSalida,
                    icon: const Icon(Icons.save_alt_rounded),
                  ),
                ]),
                if (Platform.isAndroid)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(t('traducir.android_nota'),
                        style: const TextStyle(fontSize: 11)),
                  ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _corriendo ? null : _retrotraducir,
                    icon: const Icon(Icons.compare_arrows_rounded),
                    label: Text(t('traducir.validar_retro')),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, c) {
            final origen = _panel(
              icono: Icons.visibility_rounded,
              titulo: t('traducir.panel_origen_titulo',
                  {'idioma': _idiomaVisible(_origen)}),
              subtitulo: t('traducir.panel_origen'),
              filas: _previaOrigen,
              vacio: t('traducir.panel_origen_vacio'),
              pie: t('traducir.filas_cargadas',
                  {'n': _previaOrigen.length, 'total': _totalOrigen}),
              destino: false,
            );
            final destino = _panel(
              icono: Icons.auto_awesome_rounded,
              titulo: t('traducir.panel_destino_titulo',
                  {'idioma': _idiomaVisible(_destino)}),
              subtitulo: t('traducir.panel_destino'),
              filas: _previaDestino,
              vacio: t('traducir.panel_destino_vacio'),
              pie: t('traducir.traducidas', {
                'hechas': hechas,
                'total': p?.total ?? _totalOrigen,
                'extra': _corriendo
                    ? (_pausado
                        ? t('traducir.en_pausa_extra')
                        : t('traducir.en_progreso_extra'))
                    : '',
              }),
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
                Expanded(
                  child: Text(t('traducir.progreso_titulo'),
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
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
                                  ? t('traducir.en_pausa_estado')
                                  : t('traducir.traduciendo');
                            })
                        : null,
                    icon: Icon(_pausado
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded),
                    label: Text(
                        _pausado ? t('traducir.reanudar') : t('traducir.pausar')),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: _azul, foregroundColor: Colors.white),
                    onPressed: _corriendo
                        ? () => setState(() => _cancelar = true)
                        : null,
                    icon: const Icon(Icons.power_settings_new_rounded),
                    label: Text(t('comun.cancelar')),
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
                child: Text(
                    t('traducir.estado',
                        {'estado': _estado ?? t('traducir.estado_inicial')}),
                    style: const TextStyle(fontSize: 12))),
          ]),
          if (_validacion != null) ...[
            const SizedBox(height: 8),
            for (final m in _validacion!.muestras)
              Text(
                  t('traducir.muestra', {
                    'indice': m.indice,
                    'pct': (m.puntaje * 100).toStringAsFixed(1),
                  }),
                  style:
                      const TextStyle(fontSize: 11, fontFamily: 'monospace')),
          ],
        ]);
  }
}
