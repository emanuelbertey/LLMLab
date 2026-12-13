import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'candado_pin.dart';
import 'colab_runtime.dart';
import 'colab_tareas_sql.dart';
import 'colab_task_models.dart';
import '../app/i18n.dart';
import '../services/colab_service.dart';
import 'prefabs/selector.dart';

void _copyTxt(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
        content: Text(t('comun.copiado_portapapeles')),
        duration: const Duration(seconds: 1)),
  );
}

/// Tareas Colab: plantillas Python (Tareas) + envíos con argumento
/// (Pockets) en cola secuencial. Los errores no frenan la cola.
class ColabTasksScreen extends StatefulWidget {
  final String serverUrl;
  final String proxyToken;

  const ColabTasksScreen({
    super.key,
    required this.serverUrl,
    required this.proxyToken,
  });

  @override
  State<ColabTasksScreen> createState() => _ColabTasksScreenState();
}

class _ColabTasksScreenState extends State<ColabTasksScreen>
    with WidgetsBindingObserver {
  late final ColabRuntime _runtime;
  List<ColabTask> _tasks = [];
  List<ColabPocket> _pockets = [];
  bool _connected = false;
  bool _connecting = false;
  String _connStatus = t('colab.conectando');
  bool _running = false;
  bool _storeSinAbrir = false;
  bool get _bloqueado => CandadoPin.instancia.bloqueado;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _runtime = ColabRuntime(
        serverUrl: widget.serverUrl, proxyToken: widget.proxyToken);
    _runtime.onInputRequest = _askInput;
    if (ColabService().demo) {
      // Demo --dev: conectado simulado con las tareas de ejemplo,
      // sin cuenta, sin red y sin tocar la SQL real.
      _connected = true;
      _connStatus = t('colab.conectado_demo_cpu');
      _tasks = [
        ColabTask(
          id: 'demo-mio',
          nombre: 'mio',
          code: '# mio\nprint("hola")',
        ),
        ColabTask(
          id: 'demo-cnn-lstm',
          nombre: 'CNN + LSTM char-level',
          code: '# CNN + LSTM char-level\n'
              'import torch\nprint(torch.__version__)',
          hasArg: true,
          lastArg: 'epocas=3',
          ayuda: 'epocas=N',
        ),
      ];
      _pockets = [
        ColabPocket(
          id: 'demo-p1',
          taskId: 'demo-mio',
          status: 'ok',
          output: 'hola',
        ),
        ColabPocket(
          id: 'demo-p2',
          taskId: 'demo-cnn-lstm',
          argumento: 'epocas=3',
          status: 'pendiente',
        ),
      ];
    } else {
      _connect();
      // Sin diálogo automático al entrar: se intenta abrir en
      // silencio; si la base está cifrada, un botón explícito pide
      // la pass. El candado PIN es aparte y solo al tocarlo.
      WidgetsBinding.instance.addPostFrameCallback((_) => _abrirStore());
    }
  }

  /// Abre la SQL de tareas (pide pass si falta) y vuelca a pantalla.
  /// SOLO SQL: del config.pr no se lee nada.
  Future<void> _abrirStore({bool pedirPass = false}) async {
    final r = await ColabTareasSql.cargar(context, pedirPass: pedirPass);
    if (!mounted) return;
    if (r == null) {
      setState(() => _storeSinAbrir = true);
      return;
    }
    _storeSinAbrir = false;
    final tasks = r.tasks;
    final pockets = r.pockets;
    setState(() {
      _tasks = tasks;
      // Pockets que quedaron 'running' de una sesión anterior vuelven a la cola.
      _pockets = pockets;
      for (final p in _pockets) {
        if (p.status == 'running') p.status = 'pendiente';
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _runtime.close();
    super.dispose();
  }

  /// La app se va a fondo / se cierra: guardar YA en la SQL (sin
  /// pedir pass en fondo: si no hay pass en memoria, se omite; en
  /// memoria no se pierde nada y el próximo Guardar lo escribe).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (!mounted) return;
      ColabTareasSql.guardar(context, _tasks, _pockets, silencioso: true);
    }
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _connStatus = t('colab.conectando');
    });
    try {
      await _runtime.start();
      if (!mounted) return;
      setState(() {
        _connected = true;
        _connecting = false;
        _connStatus = t('colab.conectado_punto');
      });
      _maybeRunNext();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _connecting = false;
        _connStatus = t('colab.sin_conexion_detalle', {'e': e});
      });
    }
  }

  /// Guarda en la SQL de tareas (pide pass si falta, con await: el
  /// "✓ guardado" sale DESPUÉS de escribir).
  /// [silencioso]: fondo (cola) → sin pass NO pide, retorna sin
  /// escribir (en memoria sigue todo; el próximo Guardar lo baja).
  Future<void> _persist({bool silencioso = true}) async {
    if (ColabService().demo) return;
    if (!mounted) return;
    // Nunca diálogo automático: si la base está cifrada y no hay
    // pass en memoria, queda en RAM y el banner ofrece abrirla.
    final ok = await ColabTareasSql.guardar(context, _tasks, _pockets,
        silencioso: true);
    if (!ok && mounted && !_storeSinAbrir) {
      setState(() => _storeSinAbrir = true);
    }
  }

  bool _exigirDesbloqueado() {
    if (!_bloqueado) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t('colab.candado_aviso'))),
    );
    return false;
  }

  ColabTask? _taskById(String id) {
    for (final tarea in _tasks) {
      if (tarea.id == id) return tarea;
    }
    return null;
  }

  // ---------------- Cola ----------------

  Future<void> _maybeRunNext() async {
    if (_running || !_connected || !mounted) return;
    ColabPocket? next;
    for (final p in _pockets) {
      if (p.status == 'pendiente') {
        next = p;
        break;
      }
    }
    if (next == null) return;
    final task = _taskById(next.taskId);
    setState(() => _running = true);
    if (task == null) {
      next.status = 'error';
      next.output = t('colab.tarea_origen_borrada');
    } else {
      next.status = 'running';
      final code = task.hasArg
          ? 'ARG = ${jsonEncode(next.argumento)}\n${task.code}'
          : task.code;
      try {
        if (ColabService().demo) {
          await Future<void>.delayed(const Duration(milliseconds: 600));
          next.output =
              t('colab.demo_tarea_ejecutada', {'nombre': task.nombre});
          next.status = 'ok';
        } else {
          final r = await _runtime.execute(code, onTick: (partial) {
            if (!mounted) return;
            setState(() => next!.output = partial);
          });
          next.output = r.output.isEmpty ? t('comun.sin_salida') : r.output;
          next.status = r.isError ? 'error' : 'ok';
        }
      } catch (e) {
        next.status = 'error';
        next.output = t('comun.error_detalle', {'e': e});
      }
    }
    next.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _persist(silencioso: true);
    if (!mounted) return;
    setState(() => _running = false);
    _maybeRunNext(); // termina una, manda la otra (el error no frena)
  }

  void _addPocket(ColabTask tarea, String arg) {
    setState(() {
      _pockets
          .add(ColabPocket(id: taskUid(), taskId: tarea.id, argumento: arg));
    });
    _persist();
    _maybeRunNext();
  }

  void _clearFinished() {
    if (!_exigirDesbloqueado()) return;
    setState(() {
      _pockets.removeWhere((p) => p.status == 'ok' || p.status == 'error');
    });
    _persist();
  }

  // ---------------- Diálogos ----------------

  Future<String?> _askInput(String prompt, bool password) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(t('colab.programa_pide_datos')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: password,
          decoration: InputDecoration(
            labelText: prompt.isEmpty ? t('colab.ingresa_valor') : prompt,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => Navigator.pop(ctx),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('comun.enviar'))),
        ],
      ),
    );
    final v = ctrl.text;
    ctrl.dispose();
    return v;
  }

  /// Resumen para el picker CDN: "3/5 campos · primera línea…".
  String _resumenArg(ColabTask m) {
    final ls = m.lastArg.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (ls.isEmpty) return t('colab.resumen_vacia');
    final primero = ls.first.trim();
    final corto =
        primero.length > 40 ? '${primero.substring(0, 40)}…' : primero;
    return t('colab.resumen_campos',
        {'llenos': ls.length, 'total': m.campos.length, 'primero': corto});
  }

  /// Modo prefab: elige una plantilla, la agrega y la envía.
  Future<void> _abrirPrefabs() async {
    if (!_exigirDesbloqueado()) return;
    final p = await elegirPrefab(context);
    if (p == null || !mounted) return;
    final tarea = await p.aTarea();
    if (!mounted) return;
    setState(() => _tasks.add(tarea));
    await _persist();
    if (!mounted) return;
    await _enviar(tarea);
  }

  Future<void> _createTaskDialog() async {
    if (!_exigirDesbloqueado()) return;
    final nombre = TextEditingController();
    final code = TextEditingController(
        text:
            '# Código Python...\nprint("hola", ARG if "ARG" in dir() else "")');
    bool hasArg = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(t('colab.nueva_tarea')),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nombre,
                  decoration: InputDecoration(
                      labelText: t('colab.nombre_opcional'),
                      border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: Text(t('colab.pide_argumento'))),
                  Switch(
                      value: hasArg, onChanged: (v) => setD(() => hasArg = v)),
                ]),
                const SizedBox(height: 8),
                TextField(
                  controller: code,
                  maxLines: null,
                  minLines: 5,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: InputDecoration(
                    labelText: t('colab.python_argumento_label'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(t('comun.cancelar'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(t('comun.guardar'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _tasks.add(ColabTask(
        id: taskUid(),
        nombre: nombre.text.trim().isEmpty
            ? t('colab.tarea_n', {'n': _tasks.length + 1})
            : nombre.text.trim(),
        code: code.text,
        hasArg: hasArg,
      ));
    });
    await _persist();
  }

  Future<void> _editTaskDialog(ColabTask tarea) async {
    if (!_exigirDesbloqueado()) return;
    final nombre = TextEditingController(text: tarea.nombre);
    final code = TextEditingController(text: tarea.code);
    bool hasArg = tarea.hasArg;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(t('colab.editar_tarea')),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nombre,
                  decoration: InputDecoration(
                      labelText: t('comun.nombre'),
                      border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: Text(t('colab.pide_argumento'))),
                  Switch(
                      value: hasArg, onChanged: (v) => setD(() => hasArg = v)),
                ]),
                const SizedBox(height: 8),
                TextField(
                  controller: code,
                  maxLines: null,
                  minLines: 5,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: InputDecoration(
                      labelText: t('colab.python'),
                      border: const OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (!mounted) return;
                  setState(() => _tasks.remove(tarea));
                  _persist();
                },
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                child: Text(t('colab.borrar_tarea'))),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(t('comun.cancelar'))),
            FilledButton(
                onPressed: () {
                  tarea.nombre = nombre.text.trim();
                  tarea.code = code.text;
                  tarea.hasArg = hasArg;
                  Navigator.pop(ctx);
                },
                child: Text(t('comun.guardar'))),
          ],
        ),
      ),
    );
    await _persist();
  }

  /// Enviar: crea un pocket de la tarea. Con argumento pide el valor
  /// (con lápiz opcional para tocar el Python de la plantilla).
  /// Los SLOTS se abren SIEMPRE (rellenar/guardar no necesita
  /// conexión); solo MANDAR exige runtime conectado.
  Future<void> _enviar(ColabTask tarea) async {
    if (!_exigirDesbloqueado()) return;
    if (!tarea.hasArg) {
      if (!_connected) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(t('colab.sin_conexion_no_enviar'))),
          );
        }
        return;
      }
      _addPocket(tarea, '');
      return;
    }
    final argCtrl = TextEditingController(text: tarea.lastArg);
    final codeCtrl = TextEditingController(text: tarea.code);
    // Una caja por campo (preset): prefill con el último envío por línea.
    final ultimas = tarea.lastArg.split('\n');
    final campoCtrls = [
      for (var i = 0; i < tarea.campos.length; i++)
        TextEditingController(text: i < ultimas.length ? ultimas[i] : ''),
    ];
    bool showCode = false;
    // 'mandar' | 'guardar' | null: NADA es automático (cancelar
    // descarta sin tocar lo guardado; Guardar/Mandar son explícitos).
    final sent = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(t('colab.enviar_tarea', {'nombre': tarea.nombre})),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tarea.campos.isNotEmpty) ...[
                    for (var i = 0; i < tarea.campos.length; i++) ...[
                      TextField(
                        controller: campoCtrls[i],
                        decoration: InputDecoration(
                          labelText: '${i + 1}. ${tarea.campos[i]}',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(children: [
                      Expanded(child: Text(t('colab.valores_ultimo_envio'))),
                      IconButton(
                        tooltip: t('colab.editar_python'),
                        onPressed: () => setD(() => showCode = !showCode),
                        icon: Icon(showCode ? Icons.close : Icons.edit),
                      ),
                    ]),
                  ] else
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: argCtrl,
                          autofocus: tarea.campos.isEmpty,
                          maxLines: 6,
                          minLines: 3,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 12),
                          decoration: InputDecoration(
                            labelText: t('colab.argumento_label'),
                            hintText: t('colab.argumento_hint'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: t('colab.editar_python'),
                        onPressed: () => setD(() => showCode = !showCode),
                        icon: Icon(showCode ? Icons.close : Icons.edit),
                      ),
                    ]),
                  if (tarea.ayuda.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade900,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        tarea.ayuda,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.lightBlueAccent),
                      ),
                    ),
                  ],
                  if (showCode) ...[
                    const SizedBox(height: 8),
                    // Caja fija con scroll PROPIO: antes el campo crecía
                    // sin límite y el scroll del diálogo le robaba el
                    // gesto (no se podía editar el script).
                    SizedBox(
                      height: 280,
                      child: TextField(
                        controller: codeCtrl,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        keyboardType: TextInputType.multiline,
                        scrollPhysics: const AlwaysScrollableScrollPhysics(),
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 12),
                        decoration: InputDecoration(
                            labelText: t('colab.python_desliza'),
                            border: const OutlineInputBorder()),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(t('comun.cancelar'))),
            OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'guardar'),
                icon: const Icon(Icons.save, size: 16),
                label: Text(t('comun.guardar'))),
            FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, 'mandar'),
                icon: const Icon(Icons.send, size: 16),
                label: Text(t('colab.mandar'))),
          ],
        ),
      ),
    );
    // NADA es automático: Cancelar descarta sin tocar lastArg ni
    // disco. Guardar/Mandar aplican lo escrito (con await: el cartel
    // sale DESPUÉS de escribir). Vacíos JAMÁS pisan data previa.
    void descartar() {
      for (final c in campoCtrls) {
        c.dispose();
      }
      argCtrl.dispose();
      codeCtrl.dispose();
    }

    final campoVals = campoCtrls.map((c) => c.text.trim()).toList();
    if (sent != 'mandar' && sent != 'guardar') {
      descartar();
      return;
    }
    if (codeCtrl.text != tarea.code) tarea.code = codeCtrl.text;
    final nuevoArg =
        tarea.campos.isNotEmpty ? campoVals.join('\n') : argCtrl.text;
    final todoVacio = tarea.campos.isNotEmpty
        ? campoVals.every((v) => v.isEmpty)
        : nuevoArg.trim().isEmpty;
    if (!todoVacio || tarea.lastArg.trim().isEmpty) {
      tarea.lastArg = nuevoArg;
      await _persist();
      // Prueba visible en el celu: si esto sale, quedó en la SQL.
      if (mounted) {
        final n = tarea.campos.isNotEmpty
            ? t('colab.campos_sufijo', {
                'llenos': campoVals.where((v) => v.isNotEmpty).length,
                'total': campoVals.length,
              })
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  t('colab.tarea_guardada', {'nombre': tarea.nombre}) + n)),
        );
      }
    } else if (mounted) {
      // Vacíos + había data: no se pisa, se mantiene el envío.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                t('colab.mantiene_ultimo_envio', {'nombre': tarea.nombre}))),
      );
    }
    if (sent == 'guardar' || !mounted) {
      descartar();
      return;
    }
    // sent == 'mandar': slots listos pero sin runtime → no se manda.
    if (!_connected) {
      descartar();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('colab.sin_conexion_guardados'))),
        );
      }
      return;
    }
    // Une las cajas (o el campo único) y confirma antes de mandar.
    // (lastArg ya trae lo guardado explícito de arriba.)
    // Mandar pregunta UNA sola vez (el diálogo de slots ya es la
    // confirmación): sin segundo "¿Mandar así?".
    for (final c in campoCtrls) {
      c.dispose();
    }
    // lastArg ya quedó guardado arriba (Guardar/Mandar explícitos);
    // acá solo se manda. Sin doble persist.
    if (!mounted) {
      descartar();
      return;
    }
    final aMandar = tarea.lastArg;
    descartar();
    _addPocket(tarea, aMandar);
  }

  void _duplicateTask(ColabTask tarea) {
    if (!_exigirDesbloqueado()) return;
    setState(() {
      _tasks.add(ColabTask(
        id: taskUid(),
        nombre: t('colab.nombre_copia', {'nombre': tarea.nombre}),
        code: tarea.code,
        hasArg: tarea.hasArg,
        lastArg: tarea.lastArg,
        ayuda: tarea.ayuda,
        campos: List.of(tarea.campos),
      ));
    });
    _persist();
  }

  void _rerunPocket(ColabPocket p) {
    if (!_exigirDesbloqueado()) return;
    if (_running) return;
    setState(() => p.status = 'pendiente');
    _persist();
    _maybeRunNext();
  }

  void _deletePocket(ColabPocket p) {
    if (!_exigirDesbloqueado()) return;
    if (p.status == 'running') return;
    setState(() => _pockets.remove(p));
    _persist();
  }

  Future<void> _pocketDetail(ColabPocket p) async {
    final task = _taskById(p.taskId);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(task?.nombre ?? t('colab.tarea_borrada')),
        content: SizedBox(
          width: 440,
          height: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${task?.hasArg == true ? "ARG" : t('colab.sin_arg')}: '
                  '${p.argumento.isEmpty && task?.hasArg != true ? "-" : p.argumento}'),
              const SizedBox(height: 6),
              Text(t('colab.codigo_python_dos_puntos'),
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    border: Border.all(color: Colors.white12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      task?.code ?? t('colab.borrada'),
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 11),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(t('colab.resultado'),
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    border: Border.all(
                        color: p.status == 'error'
                            ? Colors.redAccent.withValues(alpha: .4)
                            : Colors.greenAccent.withValues(alpha: .25)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      p.output.isEmpty ? t('comun.sin_salida') : p.output,
                      style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: p.status == 'error'
                              ? Colors.redAccent[100]
                              : Colors.greenAccent[100]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              _copyTxt(ctx, p.output);
            },
            icon: const Icon(Icons.copy, size: 16),
            label: Text(t('comun.copiar')),
          ),
          TextButton.icon(
            onPressed: _bloqueado
                ? null
                : () {
                    Navigator.pop(ctx);
                    _deletePocket(p);
                  },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: Text(t('comun.borrar')),
          ),
          FilledButton.icon(
            onPressed: _bloqueado
                ? null
                : () {
                    Navigator.pop(ctx);
                    _rerunPocket(p);
                  },
            icon: const Icon(Icons.play_arrow, size: 16),
            label: Text(t('comun.ejecutar')),
          ),
        ],
      ),
    );
  }

  // ---------------- UI ----------------

  /// Estado del pocket para mostrar (el valor interno no cambia).
  String _estadoPocket(String status) => switch (status) {
        'pendiente' => t('colab.estado_pendiente'),
        'running' => t('colab.estado_ejecutando'),
        'ok' => t('colab.estado_ok'),
        _ => t('colab.estado_error'),
      };

  Widget _statusIcon(String status) {
    switch (status) {
      case 'pendiente':
        return const Icon(Icons.schedule, size: 20, color: Colors.grey);
      case 'running':
        return const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2));
      case 'ok':
        return const Icon(Icons.check_circle,
            size: 20, color: Colors.greenAccent);
      default:
        return const Icon(Icons.error, size: 20, color: Colors.redAccent);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
              '${t('colab.tareas_colab')} ${_connected ? "●" : "○"}${ColabService().demo ? ' · ${t('colab.demo')}' : ''}'),
          bottom: TabBar(tabs: [
            Tab(text: t('colab.tareas')),
            Tab(child: Text(t('colab.pockets_cola'))),
          ]),
          actions: [
            BotonCandado(onCambio: () => setState(() {})),
            if (_running)
              IconButton(
                tooltip: t('colab.frenar_pocket'),
                onPressed:
                    _bloqueado ? null : () => _runtime.interruptCurrent(),
                icon: const Icon(Icons.stop, color: Colors.redAccent),
              ),
            IconButton(
              tooltip: t('colab.borrar_terminados'),
              onPressed: _pockets.isEmpty ? null : _clearFinished,
              icon: const Icon(Icons.cleaning_services, size: 20),
            ),
            IconButton(
              tooltip: t('colab.plantillas_prefab'),
              onPressed: _abrirPrefabs,
              icon: const Icon(Icons.auto_awesome, size: 20),
            ),
            IconButton(
              tooltip: t('colab.nueva_tarea'),
              onPressed: _createTaskDialog,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                Icon(_connected ? Icons.check_circle : Icons.error,
                    size: 13,
                    color: _connected ? Colors.greenAccent : Colors.redAccent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_connStatus,
                      style: const TextStyle(fontSize: 11),
                      overflow: TextOverflow.ellipsis),
                ),
                if (!_connected && !_connecting)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: t('comun.reintentar'),
                    onPressed: _connect,
                    icon: const Icon(Icons.refresh, size: 18),
                  ),
              ]),
            ),
            AvisoCandado(),
            if (_storeSinAbrir)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: Colors.blue.shade900.withValues(alpha: .35),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      t('colab.tareas_cifradas_banner'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => _abrirStore(pedirPass: true),
                    child: Text(t('colab.abrir_tareas_guardadas')),
                  ),
                ]),
              ),
            Expanded(
              child: TabBarView(children: [
                _buildTasksTab(),
                _buildPocketsTab(),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTasksTab() {
    if (_tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.playlist_add, size: 44, color: Colors.grey),
            const SizedBox(height: 8),
            Text(t('colab.sin_tareas'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _createTaskDialog,
              icon: const Icon(Icons.add),
              label: Text(t('colab.crear_tarea')),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _tasks.length,
      itemBuilder: (context, i) {
        final tarea = _tasks[i];
        // Con campos (slots): el subtítulo muestra los VALORES
        // guardados, no el código (el slot se ve en la lista).
        final preview = tarea.campos.isNotEmpty
            ? _resumenArg(tarea)
            : tarea.code.trim().split('\n').take(2).join(' ⏎ ');
        return Card(
          color: const Color(0xFF0B1220),
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            title: Text(tarea.nombre,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${tarea.hasArg ? t('colab.con_argumento') : t('colab.sin_argumento')} · $preview',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: t('comun.editar'),
                onPressed: () => _editTaskDialog(tarea),
                icon: const Icon(Icons.edit, size: 18),
              ),
              IconButton(
                tooltip: t('colab.duplicar'),
                onPressed: () => _duplicateTask(tarea),
                icon: const Icon(Icons.copy, size: 18),
              ),
              IconButton(
                tooltip: t('comun.enviar'),
                onPressed: () => _enviar(tarea),
                icon:
                    const Icon(Icons.send, size: 18, color: Colors.blueAccent),
              ),
            ]),
          ),
        );
      },
    );
  }

  Widget _buildPocketsTab() {
    if (_pockets.isEmpty) {
      return Center(
        child: Text(t('colab.sin_pockets'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.grey)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _pockets.length,
      itemBuilder: (context, i) {
        final p = _pockets[i];
        final task = _taskById(p.taskId);
        return Card(
          color: const Color(0xFF0B1220),
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: _statusIcon(p.status),
            title: Text(
              '${task?.nombre ?? t('colab.tarea_borrada_parentesis')}'
              '${task?.hasArg == true ? " · ${p.argumento}" : ""}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              p.output.isEmpty ? _estadoPocket(p.status) : p.output,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
            onTap: () => _pocketDetail(p),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: t('colab.re_ejecutar'),
                onPressed: p.status == 'running' ? null : () => _rerunPocket(p),
                icon: const Icon(Icons.play_arrow,
                    size: 18, color: Colors.greenAccent),
              ),
              IconButton(
                tooltip: t('colab.borrar_pocket'),
                onPressed:
                    p.status == 'running' ? null : () => _deletePocket(p),
                icon: const Icon(Icons.delete_outline,
                    size: 18, color: Colors.redAccent),
              ),
            ]),
          ),
        );
      },
    );
  }
}
