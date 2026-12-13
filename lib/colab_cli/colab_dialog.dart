import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'colab_auth.dart';
import 'colab_cells_screen.dart';
import 'colab_config.dart';
import 'colab_cuentas_sql.dart';
import 'colab_sessions.dart';
import 'colab_tasks_screen.dart';
import '../services/colab_service.dart';
import '../services/settings.dart';
import '../services/status_notifier.dart';
import '../app/i18n.dart';
import '../app/widgets/colab_ping_log.dart';

/// Diálogo de gestión de Colab: autenticación (loopback), sesiones, keep-alive.
/// El keep-alive vive en [ColabService] (singleton), por eso NO se detiene
/// al cerrar este diálogo: sigue corriendo en segundo plano.
Future<void> showColabDialog(BuildContext context) async {
  // Mismo auth/sesiones que la pestaña Colab (ColabService): el estado
  // es uno solo, lo que pasa acá se ve allá sin reabrir nada.
  final auth = ColabService().auth;
  final sessions = ColabService().sesionesApi;

  // La precarga nunca puede matar el tap: si la SQL de cuentas está
  // rota se muestra el error en vez de pantalla negra.
  String? preloadError;
  if (ColabService().demo) {
    // Demo --dev: sin cuenta ni red, sesión simulada del servicio.
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => _ColabDialogBody(auth: auth, sessions: sessions),
    );
    return;
  }
  try {
    await auth.loadTokens();
    // Las llaves que se guardaron en "agregar llaves" vuelven solas a
    // Settings (en memoria): no hay que pegarlas de nuevo.
    await CuentasColab.restaurarLlaves();
    // Los tokens de la SQL entran al auth si el JSON no los trajo.
    await auth.cargarGuardados();
  } catch (e) {
    preloadError = '$e';
  }

  if (!context.mounted) return;

  if (preloadError != null && !auth.isAuthenticated) {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('colab.no_abrio')),
        content: Text(t('colab.precarga_fallo', {'e': preloadError})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('comun.cerrar'))),
        ],
      ),
    );
    return;
  }

  await showDialog(
    context: context,
    builder: (ctx) => _ColabDialogBody(
      auth: auth,
      sessions: sessions,
    ),
  );
}

class _ColabDialogBody extends StatefulWidget {
  final ColabAuth auth;
  final ColabSessions sessions;

  const _ColabDialogBody({
    required this.auth,
    required this.sessions,
  });

  @override
  State<_ColabDialogBody> createState() => _ColabDialogBodyState();
}

class _ColabDialogBodyState extends State<_ColabDialogBody> {
  bool _loading = false;
  String? _error;
  List<ColabSession> _sessions = ColabService().sesiones;

  /// Repinta el log del ping cada 5s mientras el diálogo siga abierto.
  Timer? _relojLog;

  @override
  void initState() {
    super.initState();
    if (ColabService().autenticado) {
      _loadSessions();
    }
    _relojLog = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (!mounted) return;
      try {
        await ColabService().refrescarEspejo();
      } catch (_) {}
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    try {
      _relojLog?.cancel();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _startLogin() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.auth.signInInteractive();
      if (!mounted) return;
      setState(() {});
      await _loadSessions();
    } catch (e) {
      if (mounted) setState(() => _error = t('comun.error_detalle', {'e': e}));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadSessions() async {
    if (ColabService().demo) {
      if (mounted) {
        setState(() {
          _sessions = ColabService().sesiones;
          _loading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _loading = true);
    try {
      _sessions = await widget.sessions.list();
      ColabService().registrarSesiones(_sessions);
      StatusNotifier.instance.refresh();
      // Listar no arranca nada (así está bien): el auto-inicio es solo
      // al CREAR la celda (ver _createSession).
      // Servicio muerto = celda que se quita sola: si el nativo murió
      // pineando un endpoint que sigue listado, se desasigna solo.
      try {
        await ColabService().refrescarEspejo();
        final muerto = ColabService().espejoUltimoEndpoint;
        if (!ColabService().pingActivo &&
            muerto.isNotEmpty &&
            _sessions.any((s) => s.endpoint == muerto)) {
          await widget.sessions.unassign(muerto);
          _sessions = await widget.sessions.list();
          ColabService().registrarSesiones(_sessions);
          if (mounted) {
            setState(() {
              _error =
                  t('colab.celda_muerta', {'e': ColabService().espejoError});
            });
          }
        }
      } catch (_) {}
    } catch (e) {
      if (mounted)
        setState(() => _error = t('colab.error_cargando_sesiones', {'e': e}));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _createSession() async {
    if (ColabService().demo) {
      if (ColabService().sesiones.isEmpty) {
        ColabService().demo = false;
        ColabService().activarDemo();
      }
      if (mounted) {
        setState(() => _sessions = ColabService().sesiones);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(t('colab.demo_sesion_simulada'))));
      }
      return;
    }
    // Elegir acelerador antes de asignar.
    if (!mounted) return;
    final choice = await showModalBottomSheet<ColabAccelerator>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(t('colab.elegi_runtime'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            ...ColabAccelerator.values.map((a) => ListTile(
                  leading: Icon(
                    a == ColabAccelerator.cpu
                        ? Icons.memory
                        : a == ColabAccelerator.tpu
                            ? Icons.grid_view
                            : Icons.bolt,
                    color:
                        a == ColabAccelerator.cpu ? Colors.grey : Colors.amber,
                  ),
                  title: Text(a.label),
                  subtitle: a == ColabAccelerator.cpu
                      ? Text(t('colab.gratis_siempre'),
                          style: const TextStyle(fontSize: 11))
                      : a == ColabAccelerator.a100
                          ? Text(t('colab.requiere_pro'),
                              style: const TextStyle(fontSize: 11))
                          : null,
                  onTap: () => Navigator.pop(sheetCtx, a),
                )),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final antes = _sessions.map((s) => s.endpoint).toSet();
      await widget.sessions.assign(accel: choice);
      await _loadSessions();
      // AUTO-INICIO: la celda nueva entra en ping sola (servicio nativo).
      // Si ya había algo pineando no se roba: solo si no hay ping activo.
      if (!ColabService().pingActivo) {
        final nuevas = _sessions.where((s) => !antes.contains(s.endpoint));
        final primera = nuevas.isNotEmpty ? nuevas.first : null;
        final destino =
            primera ?? (_sessions.isNotEmpty ? _sessions.first : null);
        if (destino != null) {
          try {
            await ColabService().startKeepAlive(destino.endpoint);
          } catch (e) {
            _error = t('colab.celda_creada_sin_ping', {'e': e});
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = t('colab.error_creando_sesion', {'e': e});
          _loading = false;
        });
      }
    }
  }

  void _openPython(ColabSession s) {
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.pop(context);
    nav.push(MaterialPageRoute(
      builder: (_) => ColabCellsScreen(
        serverUrl: s.proxyUrl,
        proxyToken: s.proxyToken,
      ),
    ));
  }

  /// Editor manual de llaves OAuth (Client ID + Client Secret propios).
  /// Vacío = usar las embebidas. Se guardan cifradas en Settings Y en la
  /// SQL de la cuenta (app.db con la pass global), para no pegarlas más.
  Future<void> _showKeysDialog() async {
    final guardadas = await CuentasColab.leer();
    final idCtrl = TextEditingController(
        text: ColabConfig.customClientId.isNotEmpty
            ? ColabConfig.customClientId
            : '${guardadas?['client_id'] ?? ''}');
    final secCtrl = TextEditingController(
        text: ColabConfig.customClientSecret.isNotEmpty
            ? ColabConfig.customClientSecret
            : '${guardadas?['client_secret'] ?? ''}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: Text(t('colab.llaves_titulo')),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t('colab.llaves_desc'),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: idCtrl,
                decoration: InputDecoration(
                  labelText: t('colab.client_id'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: secCtrl,
                decoration: InputDecoration(
                  labelText: t('colab.client_secret'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                obscureText: true,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: Text(t('comun.cancelar')),
          ),
          TextButton(
            onPressed: () async {
              Settings.instance.colabClientId = '';
              Settings.instance.colabClientSecret = '';
              await Settings.instance.save();
              await CuentasColab.olvidar();
              if (dctx.mounted) Navigator.pop(dctx, true);
            },
            child: Text(t('colab.restablecer')),
          ),
          FilledButton(
            onPressed: () async {
              Settings.instance.colabClientId = idCtrl.text.trim();
              Settings.instance.colabClientSecret = secCtrl.text.trim();
              await Settings.instance.save();
              // A la SQL de la cuenta: la próxima vez ya están puestas.
              await CuentasColab.guardar(
                clientId: idCtrl.text.trim(),
                clientSecret: secCtrl.text.trim(),
              );
              if (dctx.mounted) Navigator.pop(dctx, true);
            },
            child: Text(t('comun.guardar')),
          ),
        ],
      ),
    );
    idCtrl.dispose();
    secCtrl.dispose();
    if (saved == true && mounted) setState(() {});
  }

  void _openTasks(ColabSession s) {
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.pop(context);
    nav.push(MaterialPageRoute(
      builder: (_) => ColabTasksScreen(
        serverUrl: s.proxyUrl,
        proxyToken: s.proxyToken,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t('colab.google_colab')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!ColabService().autenticado) ...[
              const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(t('colab.no_autenticado')),
              const SizedBox(height: 8),
              Text(
                t('colab.iniciar_sesion_desc'),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: _loading ? null : _showKeysDialog,
                icon: const Icon(Icons.key, size: 18),
                label: Text(
                  ColabConfig.usingCustomKeys
                      ? t('colab.llaves_manuales_mas')
                      : t('colab.llaves_embebidas_mas'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
            if (ColabService().autenticado) ...[
              Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(ColabService().demo
                          ? t('colab.autenticado_demo')
                          : t('colab.autenticado'))),
                  IconButton(
                    onPressed: _loading ? null : _showKeysDialog,
                    tooltip: ColabConfig.usingCustomKeys
                        ? t('colab.llaves_manuales')
                        : t('colab.llaves_embebidas'),
                    icon: const Icon(Icons.key, size: 20),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (ColabService().demo) return;
                      await widget.auth.logout();
                      ColabService().registrarLogout();
                      if (mounted) setState(() {});
                    },
                    child: Text(t('colab.salir')),
                  ),
                ],
              ),
              const Divider(),
              Row(
                children: [
                  Text(t('colab.sesiones_n', {'n': _sessions.length})),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _loading ? null : _loadSessions,
                    tooltip: t('colab.recargar'),
                  ),
                  FilledButton.icon(
                    onPressed: _loading ? null : _createSession,
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(t('comun.crear'),
                        style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
              if (_sessions.isEmpty && !_loading)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(t('colab.sin_sesiones_activas'),
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                      textAlign: TextAlign.center),
                ),
              ..._sessions.map((s) => Card(
                    color: const Color(0xFF0B1220),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        s.accelerator == 'NONE' ? Icons.memory : Icons.bolt,
                        color: s.accelerator == 'NONE'
                            ? Colors.grey
                            : Colors.amber,
                        size: 22,
                      ),
                      title: Text(s.endpoint,
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis),
                      subtitle: Text('${s.tipoLabel} · ${s.formaLabel}',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (ColabService().pingActivo &&
                              ColabService().activeEndpoint == s.endpoint)
                            const Icon(Icons.timer,
                                size: 16, color: Colors.blue),
                          IconButton(
                            tooltip: t('colab.celdas_python'),
                            icon: const Icon(Icons.terminal, size: 20),
                            onPressed: () => _openPython(s),
                          ),
                          IconButton(
                            tooltip: t('colab.tareas'),
                            icon: const Icon(Icons.playlist_add, size: 20),
                            onPressed: () => _openTasks(s),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (v) async {
                              switch (v) {
                                case 'python':
                                  _openPython(s);
                                  break;
                                case 'tareas':
                                  _openTasks(s);
                                  break;
                                case 'unassign':
                                  if (mounted) {
                                    setState(() => _loading = true);
                                  }
                                  try {
                                    // Soltar = desconectar de verdad:
                                    // unassign + frenar ping (servicio).
                                    await ColabService()
                                        .desconectarSesion(s.endpoint);
                                    await _loadSessions();
                                  } catch (e) {
                                    if (mounted) {
                                      setState(() {
                                        _error =
                                            t('colab.error_soltando', {'e': e});
                                        _loading = false;
                                      });
                                    }
                                  }
                                  break;
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                  value: 'unassign',
                                  child: Row(children: [
                                    const Icon(Icons.link_off,
                                        size: 18, color: Colors.redAccent),
                                    const SizedBox(width: 8),
                                    Text(t('colab.soltar')),
                                  ])),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )),
              if (!ColabService().pingActivo &&
                  ColabService().espejoError.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline,
                          size: 16, color: Colors.grey),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(ColabService().espejoError,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey))),
                    ],
                  ),
                ),
              if (ColabService().pingActivo)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.timer, size: 16, color: Colors.blue),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(
                              t('colab.ping_cada_60_pings',
                                      {'n': ColabService().pingsTotales}) +
                                  (ColabService().ultimoPingHora != null
                                      ? t('colab.ultimo_ping', {
                                          'hora': ColabService().ultimoPingHora
                                        })
                                      : ''),
                              style: const TextStyle(fontSize: 12))),
                      OutlinedButton.icon(
                        onPressed: () => showColabPingLog(context),
                        icon: const Icon(Icons.receipt_long_rounded, size: 16),
                        label: Text(t('comun.log')),
                      ),
                    ],
                  ),
                ),
              // COMENTADO: autodetect desactivado, el ping es solo manual
              // (botón Keep-alive de cada celda). Se deja sin borrar.
              // Row(children: [
              //   Switch(
              //       value: ColabService().autoDetect,
              //       onChanged: (v) {
              //         ColabService().autoDetect = v;
              //         setState(() {});
              //       }),
              //   const Expanded(
              //       child: Text(
              //           'Autodetectar celdas nuevas y mantenerlas vivas (avisa al enganchar/desconectar)',
              //           style: TextStyle(fontSize: 11, color: Colors.grey))),
              // ]),
            ],
            if (_loading) ...[
              const SizedBox(height: 12),
              const CircularProgressIndicator(),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_error!,
                          style:
                              const TextStyle(color: Colors.red, fontSize: 12)),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: t('comun.copiar_error'),
                      icon: const Icon(Icons.copy, size: 16),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _error!));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(t('comun.copiado')),
                              duration: const Duration(seconds: 1)),
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('comun.cerrar')),
        ),
        if (!ColabService().autenticado)
          FilledButton(
            onPressed: _loading ? null : _startLogin,
            child: Text(t('colab.iniciar_sesion')),
          ),
      ],
    );
  }
}
