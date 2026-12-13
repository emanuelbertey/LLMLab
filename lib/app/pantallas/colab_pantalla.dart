import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../colab_cli/colab_cells_screen.dart';
import '../../colab_cli/colab_dialog.dart';
import '../../colab_cli/colab_tasks_screen.dart';
import '../../colab_cli/colab_sessions.dart';
import '../../ejemplos/catalogo.dart';
import '../../services/colab_service.dart';
import '../i18n.dart';
import '../widgets/barra_superior.dart';
import '../widgets/colab_ping_log.dart';

/// Pestaña Colab: lee el estado REAL de [ColabService] (el mismo que
/// usa el diálogo cliente): autenticación, sesiones listadas y ping.
/// Sin sesión no inventa GPU/RAM: estado vacío honesto. El detalle de
/// pings vive tras el botón Log; acá solo el contador acumulado.
class ColabPantalla extends StatefulWidget {
  /// En escritorio las ventanas de Colab (Runtime, Colab Python,
  /// Tareas/Pockets, Log, Nuevo runtime) van en la barra superior
  /// a lo largo (ver [ColabPantallaState.encabezado]).
  final bool encabezadoExterno;
  const ColabPantalla({super.key, this.encabezadoExterno = false});

  @override
  State<ColabPantalla> createState() => ColabPantallaState();
}

class ColabPantallaState extends State<ColabPantalla> {
  bool _operando = false;

  /// Avisa a la shell para redibujar el encabezado externo.
  final cambios = ValueNotifier<int>(0);

  void _avisar() => cambios.value++;

  /// Barra superior común: pestañas centradas como en todas.
  Widget encabezado(BuildContext context) {
    final svc = ColabService();
    final sesion = svc.sesionPrincipal;
    void abrir(Widget pantalla) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => pantalla));
    return BarraSuperiorSeccion(
      seccion: t('colab.seccion'),
      extraIzquierda: svc.demo
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amberAccent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.amberAccent),
              ),
              child: Text(t('colab.demo'),
                  style: const TextStyle(
                      color: Colors.amberAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 12)),
            )
          : null,
      pestanas: [
        (t('colab.tab_runtime'), true, () {}),
        (
          t('colab.tab_python'),
          false,
          sesion == null
              ? null
              : () => abrir(ColabCellsScreen(
                  serverUrl: sesion.proxyUrl, proxyToken: sesion.proxyToken))
        ),
        (
          t('colab.tab_tareas'),
          false,
          sesion == null
              ? null
              : () => abrir(ColabTasksScreen(
                  serverUrl: sesion.proxyUrl, proxyToken: sesion.proxyToken))
        ),
        (t('comun.log'), false, () => showColabPingLog(context)),
      ],
      acciones: [
        IconButton(
          tooltip: t('colab.actualizar_estado'),
          onPressed: svc.cargando ? null : svc.refrescarEstado,
          icon: const Icon(Icons.refresh_rounded),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2456C8),
              foregroundColor: Colors.white),
          onPressed: () => showColabDialog(context),
          icon: const Icon(Icons.add_rounded),
          label: Text(t('colab.nuevo_runtime')),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    ColabService().addListener(_avisar);
    // Al entrar, consultar el estado real (tokens + sesiones). Si ya
    // hay ping/sesión del diálogo, se refleja sin tocar nada.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ColabService().refrescarEstado();
    });
  }

  Future<void> _ver(EjemploKernel e) async {
    final codigo = await cargarEjemplo(e);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e.nombre),
        content: SizedBox(
          width: 640,
          height: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              codigo,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: codigo)),
            child: Text(t('comun.copiar')),
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('comun.cerrar'))),
        ],
      ),
    );
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<bool> _confirmar(String titulo, String cuerpo, String accion) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Text(cuerpo),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('comun.cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(accion)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _desconectar(ColabSession s) async {
    if (!await _confirmar(
        t('colab.desconectar_runtime_titulo'),
        t('colab.desconectar_runtime_cuerpo',
            {'endpoint': s.endpoint, 'tipo': s.tipoLabel}),
        t('colab.desconectar'))) {
      return;
    }
    setState(() => _operando = true);
    try {
      await ColabService().desconectarSesion(s.endpoint);
      _aviso(t('colab.runtime_desconectado', {'endpoint': s.endpoint}));
    } catch (e) {
      _aviso(t('colab.no_desconectar', {'e': e}));
    } finally {
      if (mounted) setState(() => _operando = false);
    }
  }

  Future<void> _reiniciar(ColabSession s) async {
    if (!await _confirmar(
        t('colab.reiniciar_runtime'),
        t('colab.reiniciar_runtime_cuerpo',
            {'endpoint': s.endpoint, 'tipo': s.tipoLabel}),
        t('colab.reiniciar'))) {
      return;
    }
    setState(() => _operando = true);
    try {
      final nueva = await ColabService().reiniciarSesion(s);
      _aviso(t('colab.runtime_nuevo',
          {'endpoint': nueva.endpoint, 'tipo': nueva.tipoLabel}));
    } catch (e) {
      _aviso(t('colab.no_reiniciar', {'e': e}));
    } finally {
      if (mounted) setState(() => _operando = false);
    }
  }

  Future<void> _conectarPing(ColabSession s) async {
    setState(() => _operando = true);
    try {
      await ColabService().startKeepAlive(s.endpoint);
      final err = ColabService().espejoError;
      _aviso(err.isEmpty
          ? t('colab.ping_activo_cada', {'endpoint': s.endpoint})
          : t('colab.ping_no_arranco', {'e': err}));
    } finally {
      if (mounted) setState(() => _operando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colab = ejemplosKernel.where((e) => e.vaA('colab')).toList();
    final scripts = colab.where((e) => !e.notebook).toList();
    final cuadernos = colab.where((e) => e.notebook).toList();

    Widget tarjeta(EjemploKernel e) => Card(
          child: ListTile(
            leading: Icon(
                e.notebook ? Icons.menu_book_rounded : Icons.terminal_rounded),
            title: Text(e.nombre),
            subtitle: Text(e.descripcion, style: const TextStyle(fontSize: 11)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _ver(e),
          ),
        );

    Widget panel(List<Widget> hijos) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: hijos),
        );

    Widget chipInfo(IconData icono, String texto) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 18),
            const SizedBox(width: 6),
            Text(texto, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        );

    return ListenableBuilder(
      listenable: ColabService(),
      builder: (context, _) {
        final svc = ColabService();
        final sesion = svc.sesionPrincipal;
        final conectado = svc.haySesion;
        final enPing = svc.pingActivo;
        final estadoTexto = !svc.estadoConsultado || svc.cargando
            ? t('colab.consultando')
            : conectado
                ? ((enPing
                        ? t('colab.conectado_ping_activo')
                        : t('colab.conectado')) +
                    (svc.demo ? ' · ${t('colab.demo')}' : ''))
                : svc.autenticado
                    ? t('colab.autenticado_sin_runtime')
                    : t('colab.sin_conexion');
        final colorEstado = conectado
            ? Colors.greenAccent
            : svc.autenticado
                ? Colors.amberAccent
                : cs.onSurfaceVariant;

        return Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                Expanded(
                  child: Text(t('colab.titulo'),
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.bold)),
                ),
                if (svc.demo && !widget.encabezadoExterno)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.amberAccent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.amberAccent),
                    ),
                    child: Text(t('colab.demo'),
                        style: const TextStyle(
                            color: Colors.amberAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                if (!widget.encabezadoExterno) ...[
                  IconButton(
                    tooltip: t('colab.actualizar_estado'),
                    onPressed: svc.cargando ? null : svc.refrescarEstado,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2456C8),
                        foregroundColor: Colors.white),
                    onPressed: () => showColabDialog(context),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(t('colab.nuevo_runtime')),
                  ),
                ],
              ]),
              const SizedBox(height: 4),
              Text(svc.demo ? t('colab.subtitulo_demo') : t('colab.subtitulo')),
              const SizedBox(height: 16),
              panel([
                Row(children: [
                  Text(t('colab.runtime_activo'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(width: 10),
                  Icon(Icons.circle, size: 10, color: colorEstado),
                  const SizedBox(width: 4),
                  Text(estadoTexto, style: TextStyle(color: colorEstado)),
                  const Spacer(),
                  if (svc.cargando)
                    const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
                const SizedBox(height: 10),
                if (sesion != null) ...[
                  Text(t('colab.runtime_google', {'tipo': sesion.tipoLabel}),
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  SelectableText(sesion.endpoint,
                      style:
                          TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    chipInfo(
                        sesion.esGpu
                            ? Icons.bolt_rounded
                            : Icons.memory_rounded,
                        sesion.esGpu
                            ? t('colab.gpu_tipo', {
                                'tipo':
                                    sesion.tipoLabel.replaceFirst('GPU ', '')
                              })
                            : t('colab.cpu_sin_gpu')),
                    chipInfo(Icons.view_module_rounded,
                        t('colab.forma', {'forma': sesion.formaLabel})),
                    chipInfo(
                        Icons.timer_rounded,
                        enPing
                            ? svc.demo
                                ? t('colab.ping_demo', {'n': svc.espejoPings})
                                : t('colab.ping_cada_60',
                                    {'n': svc.espejoPings})
                            : t('colab.sin_ping_activo')),
                  ]),
                ] else ...[
                  Text(
                      svc.autenticado
                          ? t('colab.sin_runtime_activo')
                          : t('colab.no_autenticado'),
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(
                      svc.autenticado
                          ? t('colab.sin_runtime_desc')
                          : t('colab.no_autenticado_desc'),
                      style: TextStyle(color: cs.onSurfaceVariant)),
                ],
                if (sesion != null && !widget.encabezadoExterno) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ColabCellsScreen(
                            serverUrl: sesion.proxyUrl,
                            proxyToken: sesion.proxyToken,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.terminal_rounded, size: 18),
                      label: Text(t('colab.tab_python')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ColabTasksScreen(
                            serverUrl: sesion.proxyUrl,
                            proxyToken: sesion.proxyToken,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.playlist_add_rounded, size: 18),
                      label: Text(t('colab.tab_tareas')),
                    ),
                  ]),
                ],
                if (svc.errorEstado.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(svc.errorEstado,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.redAccent)),
                ],
                const SizedBox(height: 12),
                Row(children: [
                  Text(t('comun.estado_label')),
                  // Pill como guia_colab: verde sólido «Conectado y
                  // listo» con sesión; ámbar/gris honesto sin ella.
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: conectado
                          ? const Color(0xFF1E7A4C)
                          : svc.autenticado
                              ? Colors.amberAccent.withValues(alpha: 0.18)
                              : cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(999),
                      border: conectado
                          ? null
                          : Border.all(
                              color: svc.autenticado
                                  ? Colors.amberAccent
                                  : cs.outlineVariant),
                    ),
                    child: Text(
                      conectado
                          ? t('colab.conectado_listo')
                          : svc.autenticado
                              ? t('colab.autenticado')
                              : t('colab.desconectado'),
                      style: TextStyle(
                          color: conectado
                              ? Colors.white
                              : svc.autenticado
                                  ? Colors.amberAccent
                                  : cs.onSurfaceVariant,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 16),
                  // Solo el contador acumulado; el detalle va al Log.
                  Icon(Icons.timer_rounded,
                      size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(
                      t('colab.pings_contador', {'n': svc.pingsTotales}) +
                          (svc.ultimoPingHora != null
                              ? t('colab.ultimo_ping',
                                  {'hora': svc.ultimoPingHora})
                              : ''),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (!widget.encabezadoExterno) ...[
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () => showColabPingLog(context),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: Text(t('comun.log')),
                    ),
                  ],
                ]),
                if (svc.espejoError.isNotEmpty && !enPing) ...[
                  const SizedBox(height: 8),
                  Text(svc.espejoError,
                      style:
                          TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: cs.surfaceContainerHigh,
                        foregroundColor: cs.onSurface),
                    // Reiniciar opera sobre la sesión real; sin sesión
                    // no hay nada que reiniciar.
                    onPressed: (sesion == null || _operando)
                        ? null
                        : () => _reiniciar(sesion),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(t('colab.reiniciar_runtime')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (sesion == null || _operando)
                        ? null
                        : () => _desconectar(sesion),
                    icon: const Icon(Icons.link_off_rounded),
                    label: Text(t('colab.desconectar')),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        disabledForegroundColor:
                            Colors.redAccent.withValues(alpha: 0.55),
                        side: BorderSide(
                            color: Colors.redAccent.withValues(alpha: 0.55))),
                  ),
                ),
              ]),
              if (sesion == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(t('colab.reiniciar_desconectar_hint'),
                      style:
                          TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ),
              const SizedBox(height: 20),
              Text(t('colab.sesiones_cuenta'),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (svc.sesiones.isEmpty)
                panel([
                  Text(
                      svc.autenticado
                          ? t('colab.ninguna_sesion_activa')
                          : t('colab.sin_autenticar_sesiones'),
                      style: TextStyle(color: cs.onSurfaceVariant)),
                ])
              else
                for (final s in svc.sesiones) ...[
                  panel([
                    Row(children: [
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  t('colab.runtime_tipo_forma', {
                                    'tipo': s.tipoLabel,
                                    'forma': s.formaLabel
                                  }),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              SelectableText(s.endpoint,
                                  style: const TextStyle(fontSize: 12)),
                            ]),
                      ),
                      Icon(Icons.circle,
                          size: 10,
                          color: svc.activeEndpoint == s.endpoint
                              ? Colors.greenAccent
                              : Colors.amberAccent),
                      const SizedBox(width: 4),
                      Text(svc.activeEndpoint == s.endpoint
                          ? t('colab.ping_activo')
                          : t('colab.corriendo')),
                      const SizedBox(width: 12),
                      if (svc.activeEndpoint != s.endpoint)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4F8CFF),
                              side: const BorderSide(color: Color(0xFF4F8CFF))),
                          onPressed: _operando ? null : () => _conectarPing(s),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(t('colab.conectar_ping')),
                        ),
                    ]),
                  ]),
                  const SizedBox(height: 8),
                ],
              if (scripts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(t('colab.scripts_py'),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                for (final e in scripts) tarjeta(e),
              ],
              if (cuadernos.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(t('colab.cuadernos_ipynb'),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                for (final e in cuadernos) tarjeta(e),
              ],
            ]),
          ),
        ]);
      },
    );
  }
}
