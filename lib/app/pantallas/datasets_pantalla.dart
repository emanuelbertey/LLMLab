import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../dataset/filtro.dart';
import '../../dataset/llmlab_json.dart';
import '../../dataset/modelo.dart';
import '../../dataset/rangos_hf.dart';
import '../../dataset/repositorio.dart';
import '../ajustes_api.dart';
import '../i18n.dart';
import '../widgets/barra_superior.dart';
import '../widgets/comunes.dart';

class DatasetsPantalla extends StatefulWidget {
  /// En escritorio las pestanas/acciones de la ventana van en la
  /// barra superior a lo largo (ver [DatasetsPantallaState.encabezado]).
  final bool encabezadoExterno;
  const DatasetsPantalla({super.key, this.encabezadoExterno = false});

  @override
  State<DatasetsPantalla> createState() => DatasetsPantallaState();
}

class DatasetsPantallaState extends State<DatasetsPantalla> {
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
        seccion: t('datasets.titulo'),
        pestanas: [
          (t('datasets.tab_catalogo'), _pestana == 0, () => _irA(0, 0)),
          (t('datasets.tab_descargar_filas'), _pestana == 1,
              () => _irA(1, 320)),
          (t('datasets.tab_bajar_rango'), _pestana == 2, () => _irA(2, 900)),
          (t('datasets.tab_abrir_archivo'), false,
              _ocupado ? null : _abrir),
        ],
      );

  String? _ruta;
  List<FilaDataset> _filas = const [];
  String? _estado;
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
  // Rango de filas visible (guía): desde/hasta + slider + split.
  final _rDesde = TextEditingController(text: '0');
  final _rHasta = TextEditingController(text: '1000');
  RangeValues _rango = const RangeValues(0, 1000);
  static const _rangoMax = 5000.0;
  // Filas/tamaño reales por tarjeta (datasets-server /size, guía).
  final _tamanos = <String, TamanoDataset?>{};
  bool _tamanosCargando = false;
  int _tamanosGen = 0;

  @override
  void initState() {
    super.initState();
    _cargarTamanos();
  }

  Future<void> _cargarTamanos() async {
    final gen = ++_tamanosGen;
    final split = _rSplit.text.trim().isEmpty ? 'train' : _rSplit.text.trim();
    setState(() => _tamanosCargando = true);
    final svc = ServicioRangosHf();
    try {
      await Future.wait([
        for (final e in _fuentes.entries)
          if (e.key != 'Personalizado')
            svc
                .traerTamano(
                    dataset: e.value.$1,
                    config: e.value.$2,
                    split: split,
                    token: AjustesApi.instancia.hfToken)
                .then((t) {
              if (mounted && gen == _tamanosGen) {
                setState(() => _tamanos[e.key] = t);
              }
            }).catchError((_) {
              if (mounted && gen == _tamanosGen) {
                setState(() => _tamanos[e.key] = null);
              }
            }),
      ]);
    } finally {
      svc.cerrar();
      if (mounted && gen == _tamanosGen) {
        setState(() => _tamanosCargando = false);
      }
    }
  }

  @override
  void dispose() {
    _rDataset.dispose();
    _rConfig.dispose();
    _rSplit.dispose();
    _rBloque.dispose();
    _rMb.dispose();
    _rDesde.dispose();
    _rHasta.dispose();
    super.dispose();
  }

  Future<void> _abrir() async {
    final r = await elegirJsonl();
    if (r == null) return;
    setState(() {
      _ocupado = true;
      _estado = t('datasets.leyendo');
    });
    List<FilaDataset> filas;
    try {
      filas = await RepositorioDataset.leer(r);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocupado = false;
        _estado = t('datasets.error_leyendo',
            {'archivo': nombreBase(r), 'error': e});
      });
      return;
    }
    if (!mounted) return;
    final meta = RepositorioDataset.ultimosMetadatos;
    setState(() {
      _ruta = r;
      _filas = filas;
      _ocupado = false;
      _estado = t('datasets.filas_archivo',
              {'n': filas.length, 'archivo': nombreBase(r)}) +
          (meta == null ? '' : '\n${meta.descripcion}');
    });
  }

  /// Guarda SIEMPRE preguntando el destino: nunca escribe en un archivo
  /// elegido por la app. Si el destino termina en `.json` se escribe un
  /// solo documento JSON; si no, JSONL. Los dos llevan metadato llmlab.
  Future<void> _guardar(String sufijo, List<FilaDataset> filas) async {
    if (filas.isEmpty) {
      if (mounted) setState(() => _estado = t('datasets.nada_para_guardar'));
      return;
    }
    final nombre = sufijo.isEmpty ? 'dataset.jsonl' : 'dataset_$sufijo.jsonl';
    String? destino;
    if (Platform.isAndroid) {
      destino = await FilePicker.platform.saveFile(
        dialogTitle: t('comun.guardar_como'),
        fileName: nombre,
        bytes: Uint8List.fromList(utf8
            .encode(RepositorioDataset.textoJsonl(filas, origin: 'datasets'))),
      );
    } else {
      destino = await FilePicker.platform.saveFile(
        dialogTitle: t('comun.guardar_como'),
        fileName: nombre,
      );
      if (destino != null) {
        if (destino.toLowerCase().endsWith('.json')) {
          await RepositorioDataset.escribirJson(destino, filas,
              origin: 'datasets');
        } else {
          await RepositorioDataset.escribir(destino, filas, origin: 'datasets');
        }
      }
    }
    if (!mounted) return;
    setState(() {
      if (destino == null) {
        _estado = t('datasets.guardado_cancelado');
        return;
      }
      _ruta = destino;
      _filas = filas;
      _estado = t('datasets.guardado', {'n': filas.length}) +
          (Platform.isAndroid ? '' : ' → $destino');
    });
  }

  /// Trae el bloque N por rango de bytes, sin bajar el dataset entero.
  Future<void> _traerRango() async {
    final bloque = int.tryParse(_rBloque.text.trim());
    final mb = double.tryParse(_rMb.text.trim().replaceAll(',', '.'));
    if (bloque == null || bloque < 0 || mb == null || mb <= 0) {
      setState(() => _estado = t('datasets.rango_invalido_bloque'));
      return;
    }
    final svc = ServicioRangosHf();
    setState(() {
      _ocupado = true;
      _estado = t('datasets.trayendo_bloque', {'bloque': bloque});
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
            setState(() => _estado = t('datasets.bloque_progreso', {
                  'bloque': bloque,
                  'filas': filas,
                  'mb': (bytes / 1048576).toStringAsFixed(2),
                  'saltados': (saltados / 1048576).toStringAsFixed(1),
                }));
          }
        },
      );
      if (!mounted) return;
      final meta = LlmLabJson.fromRows([for (final f in r.filas) f.toJson()])
          .copyWith(
              origin: 'range', generator: '${_rDataset.text} · bloque $bloque');
      setState(() {
        _ruta = null;
        _filas = r.filas;
        _ocupado = false;
        _estado = t('datasets.bloque_listo', {
              'bloque': bloque,
              'n': r.filas.length,
              'mb': (r.bytes / 1048576).toStringAsFixed(2),
              'fin': r.agotado ? t('datasets.fin_dataset') : '',
            }) +
            '\n${meta.descripcion}';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _estado = t('datasets.error_rango', {'error': e});
        });
      }
    } finally {
      svc.cerrar();
    }
  }

  /// Descarga las filas [desde, hasta) del split elegido (guía).
  Future<void> _traerFilas() async {
    final desde = int.tryParse(_rDesde.text.trim());
    final hasta = int.tryParse(_rHasta.text.trim());
    if (desde == null || hasta == null || desde < 0 || hasta <= desde) {
      setState(() => _estado = t('datasets.rango_invalido_filas'));
      return;
    }
    if (hasta - desde > 10000) {
      setState(() =>
          _estado = t('datasets.rango_grande'));
      return;
    }
    final svc = ServicioRangosHf();
    setState(() {
      _ocupado = true;
      _estado = t('datasets.descargando_filas',
          {'desde': desde, 'hasta': hasta, 'dataset': _rDataset.text});
    });
    try {
      final r = await svc.traerFilas(
        dataset: _rDataset.text,
        config: _rConfig.text,
        split: _rSplit.text,
        desde: desde,
        hasta: hasta,
        token: AjustesApi.instancia.hfToken,
        progreso: (filas, bytes, _) {
          if (mounted) {
            setState(() => _estado = t('datasets.filas_progreso', {
                  'desde': desde,
                  'hasta': hasta,
                  'filas': filas,
                  'total': hasta - desde,
                  'mb': (bytes / 1048576).toStringAsFixed(2),
                }));
          }
        },
      );
      if (!mounted) return;
      final meta = LlmLabJson.fromRows([for (final f in r.filas) f.toJson()])
          .copyWith(
              origin: 'range',
              generator: '${_rDataset.text} · filas $desde–$hasta');
      setState(() {
        _ruta = null;
        _filas = r.filas;
        _ocupado = false;
        _estado = t('datasets.filas_listas', {
              'desde': desde,
              'hasta': desde + r.filas.length,
              'n': r.filas.length,
              'mb': (r.bytes / 1048576).toStringAsFixed(2),
              'fin': r.agotado ? t('datasets.fin_dataset') : '',
            }) +
            '\n${meta.descripcion}';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _estado = t('datasets.error_descargando', {'error': e});
        });
      }
    } finally {
      svc.cerrar();
    }
  }

  void _desdeTexto() {
    final d = int.tryParse(_rDesde.text.trim());
    final h = int.tryParse(_rHasta.text.trim());
    if (d == null || h == null || d < 0 || h <= d) return;
    setState(() => _rango = RangeValues(
        d.clamp(0, _rangoMax.toInt()).toDouble(),
        h.clamp(0, _rangoMax.toInt()).toDouble()));
  }

  Future<void> _contaminacion() async {
    final filas = _filas;
    if (filas.isEmpty) return;
    final corpusRutas = await elegirVarios();
    if (corpusRutas.isEmpty) return;
    setState(() => _ocupado = true);
    final corpus = <String>[];
    for (final r in corpusRutas) {
      corpus.addAll(await RepositorioDataset.leer(r)
          .then((v) => v.map((f) => f.texto).toList()));
    }
    final r = FiltroDataset.contaminacion(filas, corpus);
    setState(() => _ocupado = false);
    await _guardar('limpio', r.limpias); // guarda y actualiza el estado
    if (!mounted) return;
    setState(() => _estado = t('datasets.contaminacion_resultado',
        {'quitadas': r.quitadas, 'quedan': r.limpias.length}));
  }

  /// Nombre visible de cada estadística (la clave interna no cambia).
  String _statVisible(String clave) => switch (clave) {
        'total' => t('datasets.stat_total'),
        'vacias' => t('datasets.stat_vacias'),
        'repetidas' => t('datasets.stat_repetidas'),
        'largo_min' => t('datasets.stat_largo_min'),
        'largo_max' => t('datasets.stat_largo_max'),
        'largo_mediana' => t('datasets.stat_largo_mediana'),
        _ => clave,
      };

  @override
  Widget build(BuildContext context) {
    final st = FiltroDataset.estadisticas(_filas);
    return ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [
      Text(t('datasets.titulo'),
          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      TextField(
        enabled: !_ocupado,
        decoration: InputDecoration(
          hintText: t('datasets.buscar_hint'),
          prefixIcon: const Icon(Icons.search_rounded),
          border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14))),
          isDense: true,
        ),
        onSubmitted: (v) {
          if (v.trim().isEmpty) return;
          setState(() {
            _fuente = 'Personalizado';
            _rDataset.text = v.trim();
          });
        },
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(t('datasets.descargar_desde'),
                    style: const TextStyle(fontSize: 16)),
                SizedBox(
                  width: 76,
                  child: TextField(
                    controller: _rDesde,
                    enabled: !_ocupado,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                        isDense: true, border: OutlineInputBorder()),
                    onChanged: (_) => _desdeTexto(),
                  ),
                ),
                Text(t('datasets.hasta'), style: const TextStyle(fontSize: 16)),
                SizedBox(
                  width: 76,
                  child: TextField(
                    controller: _rHasta,
                    enabled: !_ocupado,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                        isDense: true, border: OutlineInputBorder()),
                    onChanged: (_) => _desdeTexto(),
                  ),
                ),
                const SizedBox(width: 16),
                Text(t('datasets.split_etiqueta'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                DropdownButton<String>(
                  value: const ['train', 'test'].contains(_rSplit.text)
                      ? _rSplit.text
                      : null,
                  hint: Text(_rSplit.text),
                  items: const [
                    DropdownMenuItem(value: 'train', child: Text('train')),
                    DropdownMenuItem(value: 'test', child: Text('test')),
                  ],
                  onChanged: _ocupado
                      ? null
                      : (v) {
                          if (v != null) {
                            setState(() {
                              _rSplit.text = v;
                              _tamanos.clear();
                            });
                            _cargarTamanos();
                          }
                        },
                ),
              ],
            ),
            Row(children: [
              Expanded(
                child: RangeSlider(
                  values: _rango,
                  min: 0,
                  max: _rangoMax,
                  labels: RangeLabels(
                      '${_rango.start.round()}', '${_rango.end.round()}'),
                  onChanged: _ocupado
                      ? null
                      : (v) => setState(() {
                            // Sin divisions (slider liso como la guía),
                            // pero salta de a 100 filas.
                            final d = (v.start / 100).round() * 100.0;
                            var h = (v.end / 100).round() * 100.0;
                            if (h <= d) h = d + 100;
                            _rango = RangeValues(d, h);
                            _rDesde.text = '${d.round()}';
                            _rHasta.text = '${h.round()}';
                          }),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2F6BFF),
                    foregroundColor: Colors.white),
                onPressed: _ocupado ? null : _traerFilas,
                child: Text(t('datasets.tab_descargar_filas')),
              ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 4),
      for (final (i, e) in _fuentes.entries.indexed)
        if (e.key != 'Personalizado')
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: Icon(
                const [
                  Icons.description_outlined,
                  Icons.menu_book_outlined,
                  Icons.chat_bubble_outline_rounded,
                ][i.clamp(0, 2)],
                size: 36,
                color: const [
                  Color(0xFF4C8DFF),
                  Color(0xFF9B6BFF),
                  Color(0xFF2EC4A6),
                ][i.clamp(0, 2)],
              ),
              title: Text(e.key,
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.bold)),
              subtitle: Text(t('datasets.tarjeta_detalle', {
                'filas': _tamanos[e.key] == null
                    ? '—'
                    : TamanoDataset.formatearFilas(_tamanos[e.key]!.filas),
                'tamano': _tamanos[e.key] == null
                    ? '—'
                    : TamanoDataset.formatearBytes(_tamanos[e.key]!.bytes),
                'dataset': e.value.$1,
                'split': _rSplit.text,
              })),
              trailing: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2F6BFF),
                    foregroundColor: Colors.white),
                onPressed: _ocupado
                    ? null
                    : () {
                        setState(() {
                          _fuente = e.key;
                          _rDataset.text = e.value.$1;
                          _rConfig.text = e.value.$2;
                        });
                        _traerFilas();
                      },
                child: Text(t('datasets.descargar')),
              ),
            ),
          ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
        child: Text(
          t('datasets.resultados', {
            'n': _fuentes.length - 1,
            'detalle': _tamanosCargando
                ? t('datasets.consultando_tamanos')
                : _tamanos.values.any((v) => v != null)
                    ? t('datasets.tamanos_reales', {'split': _rSplit.text})
                    : t('datasets.tamanos_error'),
          }),
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ),
      const SizedBox(height: 8),
      ExpansionTile(
        title: Text(t('datasets.opciones_titulo')),
        subtitle: Text(t('datasets.opciones_subtitulo', {
          'bloque': _rBloque.text,
          'mb': _rMb.text,
          'split': _rSplit.text,
        })),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  t('datasets.bloque_resumen',
                      {'bloque': _rBloque.text, 'mb': _rMb.text}),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Slider(
                value: (double.tryParse(_rBloque.text) ?? 0).clamp(0, 20),
                min: 0,
                max: 20,
                divisions: 20,
                label: t('datasets.bloque_etiqueta', {'bloque': _rBloque.text}),
                onChanged: _ocupado
                    ? null
                    : (v) =>
                        setState(() => _rBloque.text = v.round().toString()),
              ),
              Text(t('datasets.tab_bajar_rango'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(t('datasets.bajar_rango_explicacion'),
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              DropdownButton<String>(
                value: _fuente,
                isExpanded: true,
                items: [
                  for (final nombre in _fuentes.keys)
                    DropdownMenuItem(
                        value: nombre,
                        child: Text(nombre == 'Personalizado'
                            ? t('datasets.personalizado')
                            : nombre)),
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
                decoration: InputDecoration(
                    labelText: t('datasets.dataset_label'),
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _rConfig,
                    enabled: !_ocupado,
                    decoration: InputDecoration(
                        labelText: t('datasets.config_label'),
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _rSplit,
                    enabled: !_ocupado,
                    decoration: InputDecoration(
                        labelText: t('datasets.split_label'),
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
                    decoration: InputDecoration(
                        labelText: t('datasets.bloque_n_label'),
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
                    decoration: InputDecoration(
                        labelText: t('datasets.mb_bloque_label'),
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _ocupado ? null : _traerRango,
                icon: const Icon(Icons.download_rounded),
                label: Text(t('datasets.traer_bloque')),
              ),
            ]),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _ocupado ? null : _abrir,
          icon: const Icon(Icons.folder_open_rounded),
          label: Text(t('datasets.tab_abrir_archivo')),
        ),
        OutlinedButton.icon(
          onPressed: _filas.isEmpty
              ? null
              : () => _guardar('limpio', FiltroDataset.limpiar(_filas)),
          icon: const Icon(Icons.cleaning_services_rounded),
          label: Text(t('datasets.quitar_vacias')),
        ),
        OutlinedButton.icon(
          onPressed:
              _filas.isEmpty || _ocupado ? null : () => _guardar('', _filas),
          icon: const Icon(Icons.save_alt_rounded),
          label: Text(t('comun.guardar_como')),
        ),
        OutlinedButton.icon(
          onPressed: _filas.isEmpty || _ocupado ? null : _contaminacion,
          icon: const Icon(Icons.filter_alt_off_rounded),
          label: Text(t('datasets.filtrar_contaminacion')),
        ),
      ]),
      const SizedBox(height: 12),
      if (_filas.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 16, runSpacing: 4, children: [
              for (final e in st.entries)
                Text('${_statVisible(e.key)}: ${e.value}',
                    style:
                        const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ]),
          ),
        ),
      if (_ocupado) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(_estado ?? t('datasets.estado_inicial'),
              style: const TextStyle(fontSize: 12)),
      ),
      for (final f in _filas.take(20))
        ListTile(
          dense: true,
          leading: f.isChat
              ? const Icon(Icons.chat_bubble_outline_rounded, size: 18)
              : null,
          title: Text(
              f.isChat
                  ? t('datasets.mensajes', {
                      'n': f.messages.length,
                      'roles':
                          f.messages.map((m) => m['role']).join(' → '),
                    })
                  : f.instruccion.isEmpty
                      ? f.salida
                      : f.instruccion,
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          subtitle: Text(f.isChat ? f.messageFrom('assistant') : f.salida,
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
    ]);
  }
}
