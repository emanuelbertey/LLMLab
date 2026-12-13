import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../ejemplos/catalogo.dart';
import '../../kaggle/cuota_kaggle.dart';
import '../../kaggle/kaggle_api.dart' as kd;

import '../../kaggle/kaggle_service.dart';
import '../ajustes_api.dart';
import '../i18n.dart';
import '../widgets/barra_superior.dart';
import '../widgets/comunes.dart';

/// Primer ejemplo de Kaggle del tipo pedido (script o cuaderno).
EjemploKernel? _primerEjemploKaggle(bool notebook) {
  for (final e in ejemplosKernel) {
    if (e.vaA('kaggle') && e.notebook == notebook) return e;
  }
  return null;
}

/// Dataset/modelo en Kaggle, por secciones: 1 Cuenta (validar; la
/// credencial vive en Ajustes), 2 Subir, 3 Bajar, 4 Kernel —con modo
/// Script (.py) o Cuaderno (.ipynb) separados—, log y comandos.
class KagglePantalla extends StatefulWidget {
  /// En escritorio las pestanas Resumen/Kernel/Archivos van en la
  /// barra superior a lo largo (ver [KagglePantallaState.encabezado]).
  final bool encabezadoExterno;
  const KagglePantalla({super.key, this.encabezadoExterno = false});

  @override
  State<KagglePantalla> createState() => KagglePantallaState();
}

class KagglePantallaState extends State<KagglePantalla>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, initialIndex: 0, vsync: this)
    ..addListener(() => cambios.value++);

  /// Avisa a la shell para redibujar el encabezado externo.
  final cambios = ValueNotifier<int>(0);

  List<String> get _nombres => [
        t('kaggle.tab_resumen'),
        t('kaggle.tab_kernel'),
        t('kaggle.tab_archivos'),
      ];

  /// Barra superior común: pestañas centradas como en todas.
  Widget encabezado(BuildContext context) => BarraSuperiorSeccion(
        seccion: t('kaggle.seccion'),
        pestanas: [
          for (var i = 0; i < _nombres.length; i++)
            (_nombres[i], _tabs.index == i, () => _tabs.animateTo(i)),
        ],
      );

  String _cuotaTexto = '';
  CuotaKaggle? _cuotaDatos;
  final _titulo = TextEditingController(text: 'llm-lab-dataset');
  final _slug = TextEditingController();
  final _archivoRemoto = TextEditingController();
  // Descarga por rangos (como HF): desde/hasta en MB, total y log.
  final _desdeMb = TextEditingController(text: '0');
  final _hastaMb = TextEditingController();
  int? _totalRemoto;
  double _progresoRango = 0;
  final List<String> _logRangos = [];
  final _kernelSlug =
      TextEditingController(text: t('kaggle.kernel_slug_ejemplo'));
  String _acelerador = 'cpu';
  bool _correr = true;
  bool _cancelarKernel = false;
  String _kernelEstado = '';
  // Kernel: script (.py) y cuaderno (.ipynb) van por separado.
  bool _cuaderno = false;
  String? _kernelRuta;
  EjemploKernel? _ejemploScript = _primerEjemploKaggle(false);
  EjemploKernel? _ejemploCuaderno = _primerEjemploKaggle(true);

  EjemploKernel? get _ejemplo => _cuaderno ? _ejemploCuaderno : _ejemploScript;

  List<EjemploKernel> get _ejemplosDelModo => ejemplosKernel
      .where((e) => e.vaA('kaggle') && e.notebook == _cuaderno)
      .toList();

  Future<void> _elegirKernel() async {
    final r = await elegirPorExtension(_cuaderno ? 'ipynb' : 'py');
    if (r != null && mounted) setState(() => _kernelRuta = r);
  }

  bool _esModelo = false;
  bool _ocupado = false;
  String _estado = t('kaggle.estado_inicial');

  KaggleCuenta? get _cuenta {
    final a = AjustesApi.instancia;
    final c = KaggleCuenta(user: a.kaggleUser, key: a.kaggleKey);
    return c.completa ? c : null;
  }

  @override
  void dispose() {
    _titulo.dispose();
    _slug.dispose();
    _archivoRemoto.dispose();
    _desdeMb.dispose();
    _hastaMb.dispose();
    _kernelSlug.dispose();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _subir() async {
    final cuenta = _cuenta;
    if (cuenta == null) {
      setState(() => _estado = t('kaggle.cargar_cuenta_ajustes'));
      return;
    }
    final ruta = await elegirJsonl();
    if (ruta == null) return;
    final k = KaggleService();
    setState(() {
      _ocupado = true;
      _estado = t('kaggle.subiendo_archivo', {'nombre': nombreBase(ruta)});
    });
    try {
      final archivo = File(ruta);
      final slug = _esModelo
          ? await k.subirModelo(
              cuenta: cuenta, titulo: _titulo.text.trim(), archivo: archivo)
          : await k.subirDataset(
              cuenta: cuenta, titulo: _titulo.text.trim(), archivo: archivo);
      if (mounted) {
        setState(() => _estado =
            t('kaggle.subido', {'usuario': cuenta.user, 'slug': slug}));
      }
    } catch (e) {
      if (mounted)
        setState(() => _estado = t('comun.error_mayuscula', {'e': e}));
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _bajar() async {
    final cuenta = _cuenta;
    if (cuenta == null) {
      setState(() => _estado = t('kaggle.cargar_cuenta_ajustes'));
      return;
    }
    final slug = _slug.text.trim();
    final archivo = _archivoRemoto.text.trim();
    if (slug.isEmpty || archivo.isEmpty) {
      setState(() => _estado = t('kaggle.completar_dataset_remoto'));
      return;
    }
    final destino = File('${await carpetaSoporte()}/kaggle_$archivo');
    final k = KaggleService();
    setState(() => _ocupado = true);
    try {
      await k.descargarArchivoDataset(
        cuenta: cuenta,
        datasetSlug: slug,
        archivo: archivo,
        destino: destino,
      );
      if (mounted)
        setState(() => _estado = t('kaggle.bajado', {'ruta': destino.path}));
    } catch (e) {
      if (mounted)
        setState(() => _estado = t('comun.error_mayuscula', {'e': e}));
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// owner/slug del campo dataset (acepta «owner/slug» o solo slug).
  (String?, String) _ownerSlugDataset() {
    final t = _slug.text.trim();
    final i = t.indexOf('/');
    if (i > 0) return (t.substring(0, i), t.substring(i + 1));
    return (null, t);
  }

  void _logRango(String linea) {
    if (!mounted) return;
    setState(() {
      _logRangos.insert(0, linea);
      if (_logRangos.length > 8) _logRangos.removeLast();
    });
  }

  static String _fmtBytes(int b) => b >= 1024 * 1024
      ? '${(b / (1024 * 1024)).toStringAsFixed(1)} MiB'
      : b >= 1024
          ? '${(b / 1024).toStringAsFixed(1)} KiB'
          : '$b B';

  Future<void> _consultarTotal() async {
    final cuenta = _cuenta;
    final (owner, slug) = _ownerSlugDataset();
    final archivo = _archivoRemoto.text.trim();
    if (cuenta == null || slug.isEmpty || archivo.isEmpty) {
      _logRango(t('kaggle.cargar_cuenta_rango'));
      return;
    }
    final k = KaggleService();
    setState(() => _ocupado = true);
    try {
      final total = await k.totalArchivoDataset(
          cuenta: cuenta, datasetSlug: slug, archivo: archivo, owner: owner);
      if (mounted) {
        setState(() => _totalRemoto = total);
        _logRango(t('kaggle.total_remoto_bytes',
            {'tamano': _fmtBytes(total), 'bytes': total}));
      }
    } catch (e) {
      _logRango(t('kaggle.error_total', {'e': e}));
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _bajarRango() async {
    final cuenta = _cuenta;
    final (owner, slug) = _ownerSlugDataset();
    final archivo = _archivoRemoto.text.trim();
    if (cuenta == null || slug.isEmpty || archivo.isEmpty) {
      _logRango(t('kaggle.cargar_cuenta_rango'));
      return;
    }
    final desdeMb = double.tryParse(_desdeMb.text.trim()) ?? 0;
    final hastaMb = double.tryParse(_hastaMb.text.trim());
    final desde = (desdeMb * 1024 * 1024).round();
    final hasta = hastaMb == null ? null : (hastaMb * 1024 * 1024).round();
    if (desde < 0 || (hasta != null && hasta <= desde)) {
      _logRango(t('kaggle.rango_invalido'));
      return;
    }
    final ruta = await elegirDestinoGuardar(archivo);
    if (ruta == null) return;
    final destino = File(ruta);
    final k = KaggleService();
    setState(() {
      _ocupado = true;
      _progresoRango = 0;
    });
    _logRango(t('kaggle.bajando_rango', {
      'desde': _fmtBytes(desde),
      'hasta': hasta == null ? t('kaggle.fin') : _fmtBytes(hasta),
      'owner': owner ?? cuenta.user,
      'slug': slug,
      'archivo': archivo,
    }));
    try {
      final bajados = await k.descargarRangoDataset(
        cuenta: cuenta,
        datasetSlug: slug,
        archivo: archivo,
        destino: destino,
        desde: desde,
        hasta: hasta,
        owner: owner,
        onProgreso: (b, t) {
          if (mounted) {
            setState(() => _progresoRango = t == 0 ? 0 : b / t);
          }
        },
      );
      _logRango(t(
          'kaggle.rango_listo', {'tamano': _fmtBytes(bajados), 'ruta': ruta}));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(t('kaggle.descarga_rangos_lista', {'ruta': ruta}))));
      }
    } catch (e) {
      _logRango(t('kaggle.error_rango_reintentar', {'e': e}));
    } finally {
      k.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  // ---------------------------------------------------------- kernel

  /// `owner/nombre` del kernel, o null si el slug está incompleto.
  (String, String)? _ownerSlug() {
    final p = _kernelSlug.text.trim().split('/');
    if (p.length != 2 || p[0].isEmpty || p[1].isEmpty) return null;
    return (p[0], p[1]);
  }

  String get _tokenKaggle => AjustesApi.instancia.kaggleKey.trim();

  /// Manda un notebook (.ipynb) o script (.py) y, si _correr, lo ejecuta.
  Future<void> _subirKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) {
      setState(() => _kernelEstado = t('kaggle.necesita_token_slug'));
      return;
    }
    final ruta =
        _kernelRuta ?? await elegirPorExtension(_cuaderno ? 'ipynb' : 'py');
    if (ruta == null) return;
    setState(() {
      _ocupado = true;
      _kernelEstado = t('kaggle.enviando_kernel');
    });
    try {
      final r = await kd.Kaggle(_tokenKaggle).pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: await File(ruta).readAsString(),
        notebook: _cuaderno,
        acelerador: _acelerador == 'cpu' ? null : _acelerador,
        correr: _correr,
      );
      if (mounted) {
        setState(() => _kernelEstado =
            t('kaggle.kernel_enviado', {'respuesta': jsonEncode(r)}));
      }
    } catch (e) {
      if (mounted)
        setState(() => _kernelEstado = t('comun.error_mayuscula', {'e': e}));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Manda uno de los ejemplos del catálogo como kernel.
  Future<void> _enviarEjemplo() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) {
      setState(() => _kernelEstado = t('kaggle.necesita_token_slug'));
      return;
    }
    final ej = _ejemplo;
    if (ej == null) {
      setState(() => _kernelEstado = t('kaggle.sin_ejemplo_tipo', {
            'tipo':
                _cuaderno ? t('kaggle.tipo_cuaderno') : t('kaggle.tipo_script')
          }));
      return;
    }
    setState(() {
      _ocupado = true;
      _kernelEstado = t('kaggle.enviando_ejemplo', {'nombre': ej.nombre});
    });
    try {
      final codigo = await cargarEjemplo(ej);
      final r = await kd.Kaggle(_tokenKaggle).pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: codigo,
        notebook: ej.notebook,
        acelerador: _acelerador == 'cpu' ? null : _acelerador,
        correr: _correr,
      );
      if (mounted) {
        setState(() => _kernelEstado =
            t('kaggle.ejemplo_enviado', {'respuesta': jsonEncode(r)}));
      }
    } catch (e) {
      if (mounted)
        setState(() => _kernelEstado = t('comun.error_mayuscula', {'e': e}));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Flujo de un tirón (igual que bin/correr_script.dart): sube el .py,
  /// hace poll del estado cada 15 s y al terminar trae el log.
  Future<void> _correrKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) {
      setState(() => _kernelEstado = t('kaggle.necesita_token_slug'));
      return;
    }
    final ruta =
        _kernelRuta ?? await elegirPorExtension(_cuaderno ? 'ipynb' : 'py');
    if (ruta == null) return;
    final k = kd.Kaggle(_tokenKaggle);
    setState(() {
      _ocupado = true;
      _cancelarKernel = false;
      _kernelEstado = t('kaggle.subiendo');
    });
    try {
      await k.pushKernel(
        slug: _kernelSlug.text.trim(),
        titulo: os.$2,
        codigo: await File(ruta).readAsString(),
        notebook: _cuaderno,
        acelerador: _acelerador == 'cpu' ? null : _acelerador,
        correr: true,
      );
      while (!_cancelarKernel) {
        final e = await k.estadoKernel(os.$1, os.$2);
        final estado = '${e['status']}';
        if (!mounted) return;
        setState(() => _kernelEstado = '$estado · ${DateTime.now()}');
        if (estado.contains('COMPLETE') ||
            estado.contains('ERROR') ||
            estado.contains('CANCEL')) {
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 15));
      }
      final s = await k.salidaKernel(os.$1, os.$2);
      final log = '${s['log'] ?? t('comun.sin_log')}';
      if (mounted) {
        setState(() => _kernelEstado =
            log.length > 6000 ? log.substring(log.length - 6000) : log);
      }
    } catch (e) {
      if (mounted)
        setState(() => _kernelEstado = t('comun.error_mayuscula', {'e': e}));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _estadoKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) return;
    try {
      final e = await kd.Kaggle(_tokenKaggle).estadoKernel(os.$1, os.$2);
      if (mounted) {
        setState(() => _kernelEstado = '${e['status'] ?? jsonEncode(e)}');
      }
    } catch (e) {
      if (mounted)
        setState(() => _kernelEstado = t('comun.error_mayuscula', {'e': e}));
    }
  }

  Future<void> _logKernel() async {
    final os = _ownerSlug();
    if (_tokenKaggle.isEmpty || os == null) return;
    try {
      final s = await kd.Kaggle(_tokenKaggle).salidaKernel(os.$1, os.$2);
      final log = '${s['log'] ?? t('comun.sin_log')}';
      if (mounted) {
        setState(() => _kernelEstado =
            log.length > 4000 ? log.substring(log.length - 4000) : log);
      }
    } catch (e) {
      if (mounted)
        setState(() => _kernelEstado = t('comun.error_mayuscula', {'e': e}));
    }
  }

  Future<void> _cuota() async {
    if (_tokenKaggle.isEmpty) {
      setState(() => _cuotaTexto = t('kaggle.sin_token_cuota'));
      return;
    }
    setState(() => _cuotaTexto = t('kaggle.consultando_cuota'));
    try {
      final q = await kd.Kaggle(_tokenKaggle).cuota();
      final datos = CuotaKaggle.fromJson(q);
      if (!datos.valida) {
        // Nunca JSON crudo en la GUI: detalle solo al log.
        debugPrint('Cuota Kaggle sin parsear: ${jsonEncode(q)}');
        if (mounted) {
          setState(() => _cuotaTexto = t('kaggle.cuota_formato_inesperado'));
        }
        return;
      }
      if (mounted) {
        setState(() {
          _cuotaDatos = datos;
          _cuotaTexto = datos.texto;
        });
      }
    } catch (e) {
      debugPrint('Error consultando cuota Kaggle: $e');
      if (mounted) {
        setState(() => _cuotaTexto = t('kaggle.no_consultar_cuota'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hayCuenta = _cuenta != null;
    final cs = Theme.of(context).colorScheme;

    Widget tarjeta(IconData icono, String titulo, String detalle, String boton,
            VoidCallback alTocar) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant),
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icono, color: const Color(0xFF4F8CFF)),
                const SizedBox(width: 8),
                Text(titulo,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 6),
              Text(detalle, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F8CFF),
                      side: const BorderSide(color: Color(0xFF2456C8))),
                  onPressed: alTocar,
                  child: Text(boton),
                ),
              ),
            ]),
          ),
        );

    return Column(children: [
      if (!widget.encabezadoExterno)
        TabBar(controller: _tabs, tabs: [
          Tab(
              icon: const Icon(Icons.dashboard_rounded),
              text: t('kaggle.tab_resumen')),
          Tab(
              icon: const Icon(Icons.terminal_rounded),
              text: t('kaggle.tab_kernel')),
          Tab(
              icon: const Icon(Icons.folder_rounded),
              text: t('kaggle.tab_archivos')),
        ]),
      Expanded(
        child: Theme(
          // Botones grandes y legibles en Kernel/Archivos.
          data: Theme.of(context).copyWith(
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  textStyle: const TextStyle(fontSize: 15)),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  textStyle: const TextStyle(fontSize: 15)),
            ),
          ),
          child: TabBarView(controller: _tabs, children: [
            ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                Expanded(
                  child: Text(t('kaggle.seccion'),
                      style: const TextStyle(
                          fontSize: 28, fontWeight: FontWeight.bold)),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2456C8),
                      foregroundColor: Colors.white),
                  onPressed: () => _tabs.animateTo(1),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(t('kaggle.nuevo_kernel')),
                ),
              ]),
              const SizedBox(height: 2),
              Text(t('kaggle.subtitulo'), style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: const Color(0xFF4F8CFF).withValues(alpha: .5)),
                ),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.schedule_rounded,
                            color: Color(0xFF4F8CFF)),
                        const SizedBox(width: 8),
                        Text(t('kaggle.cuota_gpu_semanal'),
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const Spacer(),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                              hayCuenta
                                  ? Icons.check_circle_rounded
                                  : Icons.info_outline_rounded,
                              size: 16),
                          label: Text(hayCuenta
                              ? t('kaggle.cuenta_cargada')
                              : t('kaggle.sin_cuenta_cargada')),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      _cuotaDatos?.gpu?.texto ??
                                          (_cuotaTexto.isEmpty
                                              ? t('kaggle.horas_vacias')
                                              : t('kaggle.cuota_consultada')),
                                      style: const TextStyle(
                                          fontSize: 30,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F8CFF))),
                                  Text(t('kaggle.horas_semana'),
                                      style: const TextStyle(fontSize: 12)),
                                ]),
                            const SizedBox(width: 20),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 10),
                                    // Sin cuota consultada la barra va vacía: el % real
                                    // sale de Consultar cuota, no se inventa.
                                    LinearProgressIndicator(
                                      value: _cuotaDatos?.gpu?.fraccion ?? 0,
                                      minHeight: 8,
                                      borderRadius: BorderRadius.circular(4),
                                      backgroundColor:
                                          cs.surfaceContainerHighest,
                                      color: const Color(0xFF4F8CFF),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                        _cuotaTexto.isEmpty
                                            ? t('kaggle.utilizado_vacio')
                                            : _cuotaTexto,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12)),
                                    const SizedBox(height: 6),
                                    OutlinedButton.icon(
                                      onPressed: _ocupado ? null : _cuota,
                                      icon: const Icon(Icons.speed_rounded),
                                      label: Text(t('kaggle.consultar_cuota')),
                                    ),
                                  ]),
                            ),
                            const SizedBox(width: 20),
                            // Recursos reales del selector de acelerador del kernel;
                            // la guía lista P100, retirado en Kaggle: no va.
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t('kaggle.recursos_disponibles'),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  Text(t('kaggle.recurso_gpu_t4'),
                                      style: const TextStyle(fontSize: 12)),
                                  Text(t('kaggle.recurso_tpu'),
                                      style: const TextStyle(fontSize: 12)),
                                  Text(t('kaggle.recurso_cpu'),
                                      style: const TextStyle(fontSize: 12)),
                                ]),
                          ]),
                    ]),
              ),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                tarjeta(
                    Icons.terminal_rounded,
                    t('kaggle.tarjeta_kernels_titulo'),
                    t('kaggle.tarjeta_kernels_detalle'),
                    t('kaggle.ir_a_kernel'),
                    () => _tabs.animateTo(1)),
                const SizedBox(width: 10),
                tarjeta(
                    Icons.storage_rounded,
                    t('kaggle.tarjeta_datasets_titulo'),
                    t('kaggle.tarjeta_datasets_detalle'),
                    t('kaggle.subir_bajar'), () {
                  setState(() => _esModelo = false);
                  _tabs.animateTo(2);
                }),
                const SizedBox(width: 10),
                tarjeta(
                    Icons.view_in_ar_rounded,
                    t('kaggle.modelos'),
                    t('kaggle.tarjeta_modelos_detalle'),
                    t('kaggle.subir_modelo'), () {
                  setState(() => _esModelo = true);
                  _tabs.animateTo(2);
                }),
              ]),
              if (_ocupado) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 6),
              Text(_estado, style: const TextStyle(fontSize: 12)),
            ]),
            ListView(padding: const EdgeInsets.all(16), children: [
              Text(t('kaggle.kernel_intro'),
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              TextField(
                controller: _kernelSlug,
                decoration: InputDecoration(
                    labelText: t('kaggle.slug_owner_nombre'),
                    border: const OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.code_rounded),
                      label: Text(t('kaggle.script_py'))),
                  ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.book_rounded),
                      label: Text(t('kaggle.cuaderno_ipynb'))),
                ],
                selected: {_cuaderno},
                onSelectionChanged: _ocupado
                    ? null
                    : (s) => setState(() {
                          _cuaderno = s.first;
                          _kernelRuta = null;
                        }),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _ocupado ? null : _elegirKernel,
                icon: const Icon(Icons.folder_open_rounded),
                label: Text(_kernelRuta == null
                    ? (_cuaderno
                        ? t('kaggle.elegir_cuaderno')
                        : t('kaggle.elegir_script'))
                    : nombreBase(_kernelRuta!)),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(t('kaggle.acelerador')),
                  DropdownButton<String>(
                    value: _acelerador,
                    items: [
                      DropdownMenuItem(
                          value: 'cpu', child: Text(t('kaggle.cpu'))),
                      DropdownMenuItem(
                          value: 'NvidiaTeslaT4',
                          child: Text(t('kaggle.gpu_t4'))),
                      DropdownMenuItem(
                          value: 'TpuV5E8', child: Text(t('kaggle.tpu_v5e8'))),
                    ],
                    onChanged: (v) => setState(() => _acelerador = v ?? 'cpu'),
                  ),
                  FilterChip(
                    label: Text(t('kaggle.ejecutar_al_subir')),
                    selected: _correr,
                    onSelected: (v) => setState(() => _correr = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(t('kaggle.ejemplo_para_enviar')),
              const SizedBox(height: 4),
              if (_ejemplosDelModo.isEmpty)
                Text(t('kaggle.sin_ejemplos_tipo'),
                    style: const TextStyle(fontSize: 12))
              else
                DropdownButton<EjemploKernel>(
                  value: _ejemplo,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    for (final e in _ejemplosDelModo)
                      DropdownMenuItem(
                        value: e,
                        child: Text(
                            t('kaggle.ejemplo_nombre', {'nombre': e.nombre}),
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _ocupado
                      ? null
                      : (v) {
                          if (v == null) return;
                          setState(() {
                            if (_cuaderno) {
                              _ejemploCuaderno = v;
                            } else {
                              _ejemploScript = v;
                            }
                          });
                        },
                ),
              const SizedBox(height: 8),
              Text(t('kaggle.comandos'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: _ocupado ? null : _correrKernel,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(t('kaggle.ejecutar_log')),
                ),
                FilledButton.tonalIcon(
                  onPressed: _ocupado ? null : _subirKernel,
                  icon: const Icon(Icons.rocket_launch_rounded),
                  label: Text(t('kaggle.subir_kernel')),
                ),
                OutlinedButton.icon(
                  onPressed:
                      (_ocupado || _ejemplo == null) ? null : _enviarEjemplo,
                  icon: const Icon(Icons.send_rounded),
                  label: Text(t('kaggle.enviar_ejemplo')),
                ),
              ]),
              const SizedBox(height: 8),
              Text(t('kaggle.consultar'), style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _estadoKernel,
                  icon: const Icon(Icons.query_stats_rounded),
                  label: Text(t('comun.estado')),
                ),
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _logKernel,
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: Text(t('comun.log')),
                ),
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _cuota,
                  icon: const Icon(Icons.speed_rounded),
                  label: Text(t('kaggle.cuota')),
                ),
                if (_ocupado && !_cancelarKernel)
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _cancelarKernel = true),
                    icon: const Icon(Icons.stop_rounded),
                    label: Text(t('kaggle.detener')),
                  ),
              ]),
              if (_kernelEstado.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(t('kaggle.log_salida'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: SelectableText(_kernelEstado,
                          style: const TextStyle(
                              fontSize: 11, fontFamily: 'monospace')),
                    ),
                  ),
                ),
              ]
            ]),
            ListView(padding: const EdgeInsets.all(16), children: [
              Text(t('kaggle.subir_dataset_modelo'),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _titulo,
                    decoration: InputDecoration(
                        labelText: t('kaggle.titulo_dataset_modelo'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                        value: false, label: Text(t('kaggle.dataset'))),
                    ButtonSegment(value: true, label: Text(t('kaggle.modelo'))),
                  ],
                  selected: {_esModelo},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) =>
                      setState(() => _esModelo = s.first),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: _ocupado ? null : _subir,
                  icon: const Icon(Icons.upload_rounded),
                  label: Text(_esModelo
                      ? t('kaggle.subir_modelo')
                      : t('kaggle.subir_dataset')),
                ),
              ]),
              const Divider(height: 40),
              Text(t('kaggle.bajar_archivo_dataset'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _slug,
                    decoration: InputDecoration(
                        labelText: t('kaggle.owner_slug_dataset'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _archivoRemoto,
                    decoration: InputDecoration(
                        labelText: t('kaggle.archivo_remoto'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _ocupado ? null : _bajar,
                icon: const Icon(Icons.download_rounded),
                label: Text(t('kaggle.bajar_archivo_entero')),
              ),
              const Divider(height: 40),
              Text(t('kaggle.bajar_rangos_titulo'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(t('kaggle.bajar_rangos_desc'),
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _desdeMb,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: t('kaggle.desde_mib'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _hastaMb,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: t('kaggle.hasta_mib'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _consultarTotal,
                  icon: const Icon(Icons.straighten_rounded),
                  label: Text(t('kaggle.consultar_total')),
                ),
              ]),
              if (_totalRemoto != null) ...[
                const SizedBox(height: 8),
                Text(t('kaggle.total_remoto',
                    {'tamano': _fmtBytes(_totalRemoto!)})),
                RangeSlider(
                  values: RangeValues(
                    (double.tryParse(_desdeMb.text) ?? 0)
                        .clamp(0, _totalRemoto! / (1024 * 1024)),
                    (double.tryParse(_hastaMb.text) ??
                            _totalRemoto! / (1024 * 1024))
                        .clamp(0, _totalRemoto! / (1024 * 1024)),
                  ),
                  min: 0,
                  max: _totalRemoto! / (1024 * 1024),
                  labels: RangeLabels(_desdeMb.text, _hastaMb.text),
                  onChanged: _ocupado
                      ? null
                      : (v) => setState(() {
                            _desdeMb.text = v.start.toStringAsFixed(1);
                            _hastaMb.text = v.end.toStringAsFixed(1);
                          }),
                ),
              ],
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _ocupado ? null : _bajarRango,
                icon: const Icon(Icons.download_rounded),
                label: Text(t('kaggle.descargar_rango')),
              ),
              if (_ocupado && _progresoRango > 0) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _progresoRango),
                Text(
                    t('kaggle.porcentaje_rango',
                        {'n': (_progresoRango * 100).toStringAsFixed(0)}),
                    style: const TextStyle(fontSize: 12)),
              ],
              if (_logRangos.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final l in _logRangos)
                  Text(l, style: const TextStyle(fontSize: 12)),
              ],
            ]),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Row(children: [
          Icon(
              hayCuenta
                  ? Icons.check_circle_rounded
                  : Icons.info_outline_rounded,
              size: 16,
              color: hayCuenta ? Colors.greenAccent : cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
                hayCuenta
                    ? t('kaggle.cuenta_cargada_como',
                        {'usuario': _cuenta!.user})
                    : t('kaggle.sin_cuenta_footer'),
                style: const TextStyle(fontSize: 12)),
          ),
        ]),
      ),
    ]);
  }
}
