import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../colab_cli/colab_cells_screen.dart';
import '../../colab_cli/colab_dialog.dart';
import '../../colab_cli/colab_tasks_screen.dart';
import '../../colab_cli/colab_sessions.dart';
import '../../ejemplos/catalogo.dart';
import '../../services/colab_service.dart';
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

  /// Barra superior a lo largo: icono + LLMLab + badge Colab a la
  /// izquierda; ventanas de la seccion a la derecha. Altura fija 76.
  Widget encabezado(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final svc = ColabService();
    final sesion = svc.sesionPrincipal;
    Widget pill(String nombre, {bool sel = false, VoidCallback? onTap}) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color:
                  sel ? cs.surfaceContainerLowest : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
              border: Border(
                  bottom: BorderSide(
                      color: sel ? const Color(0xFF2F6BFF) : Colors.transparent,
                      width: 3)),
            ),
            child: Text(nombre,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: onTap == null && !sel
                        ? cs.onSurfaceVariant.withValues(alpha: 0.45)
                        : sel
                            ? cs.onSurface
                            : cs.onSurfaceVariant)),
          ),
        ),
      );
    }

    return Container(
      height: 76,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset('assets/icon.png',
              width: 44, height: 44, fit: BoxFit.contain),
        ),
        const SizedBox(width: 10),
        const Text('LLMLab',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(width: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [
              Color(0xFF2B5CFF),
              Color(0xFF7C5CFC),
            ]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text('Colab',
              style:
                  TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        if (svc.demo) ...[
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.amberAccent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.amberAccent),
            ),
            child: const Text('demo (--dev)',
                style: TextStyle(
                    color: Colors.amberAccent,
                    fontWeight: FontWeight.bold,
                    fontSize: 12)),
          ),
        ],
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              pill('Runtime', sel: true, onTap: () {}),
              pill('Colab Python',
                  onTap: sesion == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ColabCellsScreen(
                                serverUrl: sesion.proxyUrl,
                                proxyToken: sesion.proxyToken,
                              ),
                            ),
                          )),
              pill('Tareas / Pockets',
                  onTap: sesion == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ColabTasksScreen(
                                serverUrl: sesion.proxyUrl,
                                proxyToken: sesion.proxyToken,
                              ),
                            ),
                          )),
              pill('Log', onTap: () => showColabPingLog(context)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          tooltip: 'Actualizar estado',
          onPressed: svc.cargando ? null : svc.refrescarEstado,
          icon: const Icon(Icons.refresh_rounded),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2456C8),
              foregroundColor: Colors.white),
          onPressed: () => showColabDialog(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Nuevo runtime'),
        ),
      ]),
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
            child: const Text('Copiar'),
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      ),
    );
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto)));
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
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(accion)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _desconectar(ColabSession s) async {
    if (!await _confirmar(
        'Desconectar runtime',
        'Se suelta la sesión ${s.endpoint} (${s.tipoLabel}) en Colab '
            'y se frena el ping. Lo que corría ahí se pierde.',
        'Desconectar')) {
      return;
    }
    setState(() => _operando = true);
    try {
      await ColabService().desconectarSesion(s.endpoint);
      _aviso('Runtime desconectado: ${s.endpoint}');
    } catch (e) {
      _aviso('No se pudo desconectar: $e');
    } finally {
      if (mounted) setState(() => _operando = false);
    }
  }

  Future<void> _reiniciar(ColabSession s) async {
    if (!await _confirmar(
        'Reiniciar runtime',
        'Se suelta la sesión ${s.endpoint} (${s.tipoLabel}) y se crea '
            'otra igual, con ping nuevo.',
        'Reiniciar')) {
      return;
    }
    setState(() => _operando = true);
    try {
      final nueva = await ColabService().reiniciarSesion(s);
      _aviso('Runtime nuevo: ${nueva.endpoint} (${nueva.tipoLabel})');
    } catch (e) {
      _aviso('No se pudo reiniciar: $e');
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
          ? 'Ping activo cada 60s: ${s.endpoint}'
          : 'Ping no arrancó: $err');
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
            subtitle:
                Text(e.descripcion, style: const TextStyle(fontSize: 11)),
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
            ? 'Consultando Colab…'
            : conectado
                ? (enPing
                        ? 'Conectado · ping activo${svc.demo ? ' · demo (--dev)' : ''}'
                        : 'Conectado${svc.demo ? ' · demo (--dev)' : ''}')
                : svc.autenticado
                    ? 'Autenticado · sin runtime'
                    : 'Sin conexión';
        final colorEstado = conectado
            ? Colors.greenAccent
            : svc.autenticado
                ? Colors.amberAccent
                : cs.onSurfaceVariant;

        return Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                const Expanded(
                  child: Text('Colab — Entornos de ejecución',
                      style:
                          TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                ),
                if (svc.demo && !widget.encabezadoExterno)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.amberAccent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.amberAccent),
                    ),
                    child: const Text('demo (--dev)',
                        style: TextStyle(
                            color: Colors.amberAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                if (!widget.encabezadoExterno) ...[
                  IconButton(
                    tooltip: 'Actualizar estado',
                    onPressed: svc.cargando ? null : svc.refrescarEstado,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2456C8),
                        foregroundColor: Colors.white),
                    onPressed: () => showColabDialog(context),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Nuevo runtime'),
                  ),
                ],
              ]),
              const SizedBox(height: 4),
              Text(svc.demo
                  ? 'Modo demo (--dev): sesión simulada sin cuenta para '
                      'ver la GUI. En uso normal acá va tu cuenta real.'
                  : 'Gestiona y conecta tus runtimes de Google Colab '
                      'desde LLMLab. El estado de acá es el real de tu '
                      'cuenta: sesiones, ping y logs.'),
              const SizedBox(height: 16),
              panel([
                Row(children: [
                  const Text('Runtime activo',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(width: 10),
                  Icon(Icons.circle, size: 10, color: colorEstado),
                  const SizedBox(width: 4),
                  Text(estadoTexto,
                      style: TextStyle(color: colorEstado)),
                  const Spacer(),
                  if (svc.cargando)
                    const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
                const SizedBox(height: 10),
                if (sesion != null) ...[
                  Text('Runtime: ${sesion.tipoLabel} · Google Colab',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  SelectableText(sesion.endpoint,
                      style: TextStyle(
                          fontSize: 13, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    chipInfo(
                        sesion.esGpu
                            ? Icons.bolt_rounded
                            : Icons.memory_rounded,
                        sesion.esGpu
                            ? 'GPU: ${sesion.tipoLabel.replaceFirst('GPU ', '')}'
                            : 'CPU · sin GPU'),
                    chipInfo(Icons.view_module_rounded,
                        'Forma: ${sesion.formaLabel}'),
                    chipInfo(
                        Icons.timer_rounded,
                        enPing
                            ? svc.demo
                                ? 'Ping demo cada 5s · ${svc.espejoPings} en esta sesión'
                                : 'Ping cada 60s · ${svc.espejoPings} en esta sesión'
                            : 'Sin ping activo'),
                  ]),
                ] else ...[
                  Text(
                      svc.autenticado
                          ? 'Sin runtime activo'
                          : 'No autenticado con Google Colab',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(
                      svc.autenticado
                          ? 'Tu cuenta está autenticada pero no hay ninguna '
                              'sesión corriendo. Tocá Nuevo runtime para '
                              'crear una (CPU, GPU o TPU).'
                          : 'Tocá Nuevo runtime para iniciar sesión con '
                              'Google y crear un runtime (CPU, GPU o TPU).',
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
                      label: const Text('Colab Python'),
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
                      label: const Text('Tareas / Pockets'),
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
                  const Text('Estado: '),
                  Chip(
                    label: Text(conectado
                        ? 'Conectado'
                        : svc.autenticado
                            ? 'Autenticado'
                            : 'Desconectado'),
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 16),
                  // Solo el contador acumulado; el detalle va al Log.
                  Icon(Icons.timer_rounded,
                      size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(
                      'Pings: ${svc.pingsTotales}'
                      '${svc.ultimoPingHora != null ? ' · último ${svc.ultimoPingHora} ok' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (!widget.encabezadoExterno) ...[
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () => showColabPingLog(context),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('Log'),
                    ),
                  ],
                ]),
                if (svc.espejoError.isNotEmpty && !enPing) ...[
                  const SizedBox(height: 8),
                  Text(svc.espejoError,
                      style: TextStyle(
                          fontSize: 12, color: cs.onSurfaceVariant)),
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
                    label: const Text('Reiniciar runtime'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (sesion == null || _operando)
                        ? null
                        : () => _desconectar(sesion),
                    icon: const Icon(Icons.link_off_rounded),
                    label: const Text('Desconectar'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        disabledForegroundColor:
                            Colors.redAccent.withValues(alpha: 0.55),
                        side: BorderSide(
                            color:
                                Colors.redAccent.withValues(alpha: 0.55))),
                  ),
                ),
              ]),
              if (sesion == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      'Reiniciar y Desconectar se habilitan cuando hay '
                      'un runtime corriendo.',
                      style: TextStyle(
                          fontSize: 12, color: cs.onSurfaceVariant)),
                ),
              const SizedBox(height: 20),
              const Text('Sesiones en tu cuenta',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (svc.sesiones.isEmpty)
                panel([
                  Text(
                      svc.autenticado
                          ? 'Ninguna sesión activa en Colab.'
                          : 'Sin autenticar no se pueden listar sesiones.',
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
                              Text('Runtime: ${s.tipoLabel} · ${s.formaLabel}',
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
                          ? 'Ping activo'
                          : 'Corriendo'),
                      const SizedBox(width: 12),
                      if (svc.activeEndpoint != s.endpoint)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4F8CFF),
                              side: const BorderSide(
                                  color: Color(0xFF4F8CFF))),
                          onPressed:
                              _operando ? null : () => _conectarPing(s),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Conectar ping'),
                        ),
                    ]),
                  ]),
                  const SizedBox(height: 8),
                ],
              if (scripts.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Scripts (.py)',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                for (final e in scripts) tarjeta(e),
              ],
              if (cuadernos.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Cuadernos (.ipynb)',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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
