import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/notificaciones/notificador.dart';
import '../../services/app_db.dart';
import '../../services/settings.dart';
import '../ajustes_api.dart';

class AjustesPantalla extends StatefulWidget {
  const AjustesPantalla({super.key});

  @override
  State<AjustesPantalla> createState() => _AjustesPantallaState();
}

class _AjustesPantallaState extends State<AjustesPantalla> {
  final _nombre = TextEditingController();
  final _base = TextEditingController();
  final _modelo = TextEditingController();
  final _nuevaKey = TextEditingController();
  final _nuevaClavePool = TextEditingController();
  final _hfToken = TextEditingController();
  final _kaggleUser = TextEditingController();
  final _kaggleKey = TextEditingController();
  String _estado = '';
  String _selId = '';

  AjustesApi get _a => AjustesApi.instancia;

  PerfilModelo? get _sel {
    for (final p in _a.perfiles) {
      if (p.id == _selId) return p;
    }
    return _a.perfiles.isEmpty ? null : _a.perfiles.first;
  }

  void _cargarPerfil(String id) {
    final p = _a.perfiles
        .firstWhere((e) => e.id == id, orElse: () => _a.perfiles.first);
    _selId = p.id;
    _nombre.text = p.nombre;
    _base.text = p.baseUrl;
    _modelo.text = p.modelo;
  }

  void _temaCambio() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    Settings.instance.addListener(_temaCambio);
    final a = AjustesApi.instancia;
    _selId = a.perfilActivoId;
    _cargarPerfil(_selId);
    _hfToken.text = a.hfToken;
    _kaggleUser.text = a.kaggleUser;
    _kaggleKey.text = a.kaggleKey;
  }

  @override
  void dispose() {
    Settings.instance.removeListener(_temaCambio);
    _nombre.dispose();
    _base.dispose();
    _modelo.dispose();
    _nuevaKey.dispose();
    _nuevaClavePool.dispose();
    _hfToken.dispose();
    _kaggleUser.dispose();
    _kaggleKey.dispose();
    super.dispose();
  }

  // Cada sección guarda lo suyo: modelo, HF y Kaggle van separados.
  Future<void> _guardarModelo() async {
    final p = _sel;
    if (p == null) return;
    p
      ..nombre = _nombre.text.trim().isEmpty ? 'Modelo' : _nombre.text.trim()
      ..baseUrl = _base.text.trim()
      ..modelo = _modelo.text.trim();
    _a.perfilActivoId = p.id;
    await _a.guardar();
    if (mounted) setState(() => _estado = 'Modelos guardados');
  }

  /// Crea un modelo clonando el actual: mismo proveedor y mismas
  /// claves. Sólo hay que completar el nombre del modelo.
  void _nuevoModelo() {
    final b = _sel;
    final p = PerfilModelo(
      id: 'm${DateTime.now().millisecondsSinceEpoch}',
      nombre: b == null ? 'Nuevo modelo' : '${b.nombre} (copia)',
      baseUrl: b?.baseUrl ?? 'https://openrouter.ai/api/v1',
      modelo: '',
      apiKeys: b == null ? null : [...b.apiKeys],
      activa: b?.activa ?? 0,
    );
    setState(() {
      _a.perfiles.add(p);
      _cargarPerfil(p.id);
      _estado = 'Modelo añadido: mismo proveedor y clave que el actual. '
          'Sólo completá el nombre del modelo.';
    });
  }

  static String _mask(String v) =>
      '••••${v.length > 4 ? v.substring(v.length - 4) : v}';

  void _agregarClavePool() {
    final v = _nuevaClavePool.text.trim();
    if (v.isEmpty) return;
    _a.agregarClave(v);
    setState(() {
      _nuevaClavePool.clear();
      _estado = 'Clave guardada. Tocá una clave para crear un modelo con ella.';
    });
  }

  /// Crea un modelo nuevo reutilizando una clave guardada, sin
  /// volver a tipearla: hereda proveedor y clave del modelo actual.
  void _crearModeloConClave(ClaveApi c) {
    // El proveedor sale de un modelo que ya usa esta clave (ej. la
    // clave de OpenCode/Grok): sólo falta escribir el modelo nuevo.
    var baseUrl = _sel?.baseUrl ?? 'https://openrouter.ai/api/v1';
    for (final otro in _a.perfiles) {
      if (otro.apiKeys.contains(c.valor)) {
        baseUrl = otro.baseUrl;
        break;
      }
    }
    final p = PerfilModelo(
      id: 'm${DateTime.now().millisecondsSinceEpoch}',
      nombre: 'Nuevo modelo',
      baseUrl: baseUrl,
      modelo: '',
      apiKeys: [c.valor],
    );
    setState(() {
      _a.perfiles.add(p);
      _cargarPerfil(p.id);
      _estado = 'Modelo añadido a la clave ${_mask(c.valor)}: '
          'completá el nombre del modelo y Guardar modelos.';
    });
  }

  Future<void> _editarClave(ClaveApi c) async {
    final nombreC = TextEditingController(text: c.nombre);
    final valorC = TextEditingController(text: c.valor);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar clave'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: nombreC,
              decoration: const InputDecoration(labelText: 'Nombre (opcional)')),
          TextField(
              controller: valorC,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Clave API')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Guardar')),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => _a.editarClave(c.id,
          nombre: nombreC.text, valor: valorC.text));
    }
    nombreC.dispose();
    valorC.dispose();
  }

  Future<void> _accionesClave(ClaveApi c) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(c.nombre.isEmpty ? _mask(c.valor) : c.nombre),
            subtitle: Text('en ${_a.usosDeClave(c.valor)} modelo(s)'),
          ),
          ListTile(
            leading: const Icon(Icons.add_circle_outline_rounded),
            title: const Text('Añadir modelo a esta clave'),
            onTap: () {
              Navigator.pop(ctx);
              _crearModeloConClave(c);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_rounded),
            title: const Text('Editar clave'),
            onTap: () {
              Navigator.pop(ctx);
              _editarClave(c);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded,
                color: Colors.redAccent),
            title: const Text('Borrar clave',
                style: TextStyle(color: Colors.redAccent)),
            onTap: () {
              Navigator.pop(ctx);
              setState(() {
                _a.borrarClave(c.id);
                _estado = 'Clave borrada de todos los modelos';
              });
            },
          ),
        ]),
      ),
    );
  }

  void _eliminarModelo() {
    final p = _sel;
    if (p == null || _a.perfiles.length <= 1) return;
    setState(() {
      _a.perfiles.remove(p);
      if (_a.perfilActivoId == p.id) {
        _a.perfilActivoId = _a.perfiles.first.id;
      }
      _cargarPerfil(_a.perfiles.first.id);
      _estado = 'Modelo eliminado (tocá Guardar modelos)';
    });
  }

  void _agregarKey() {
    final p = _sel;
    final k = _nuevaKey.text.trim();
    if (p == null || k.isEmpty) return;
    if (p.apiKeys.contains(k)) {
      setState(() => _estado = 'Esa clave ya está en este modelo');
      return;
    }
    setState(() {
      p.apiKeys.add(k);
      if (p.apiKeys.length == 1) p.activa = 0;
      _nuevaKey.clear();
      _estado = 'Clave agregada a ${p.nombre} (tocá Guardar modelos)';
    });
  }

  void _usarKey(int i) {
    final p = _sel;
    if (p == null) return;
    setState(() => p.activa = i);
  }

  void _quitarKey(int i) {
    final p = _sel;
    if (p == null) return;
    setState(() {
      p.apiKeys.removeAt(i);
      if (p.activa >= p.apiKeys.length) {
        p.activa = p.apiKeys.isEmpty ? 0 : p.apiKeys.length - 1;
      }
    });
  }

  Future<void> _guardarHf() async {
    AjustesApi.instancia.hfToken = _hfToken.text.trim();
    await AjustesApi.instancia.guardar();
    if (mounted) setState(() => _estado = 'Token de HF guardado');
  }

  Future<void> _guardarKaggle() async {
    AjustesApi.instancia
      ..kaggleUser = _kaggleUser.text.trim()
      ..kaggleKey = _kaggleKey.text.trim();
    await AjustesApi.instancia.guardar();
    if (mounted) setState(() => _estado = 'Cuenta Kaggle guardada');
  }

  // ---------------------------------------------------------------- tema

  Widget _seccionTema() {
    final s = Settings.instance;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Apariencia', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 'claro', label: Text('Claro')),
          ButtonSegment(value: 'oscuro', label: Text('Oscuro')),
          ButtonSegment(value: 'sistema', label: Text('Sistema')),
        ],
        selected: {s.tema},
        onSelectionChanged: (v) => s.setTema(v.first),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () =>
            Notificador.crear().mostrar('lmmlab', 'Notificación de prueba'),
        icon: const Icon(Icons.notifications_active_rounded),
        label: const Text('Probar notificación'),
      ),
    ]);
  }

  // ------------------------------------------------------- SQL de cuenta

  Future<void> _aplicarSql(String ruta) async {
    final anterior = AppDb.rutaAlterna;
    AppDb.rutaAlterna = ruta;
    try {
      // Probar antes de aceptar: si no abre (otra pass, archivo roto),
      // se vuelve al anterior y no se rompe la app.
      final db = await AppDb.abrirDb();
      db.dispose();
    } catch (e) {
      AppDb.rutaAlterna = anterior;
      if (mounted) setState(() => _estado = 'Ese SQL no abre: $e');
      return;
    }
    Settings.instance.sqlCuentaRuta = ruta;
    await Settings.instance.save();
    if (mounted) {
      setState(() => _estado = ruta.isEmpty
          ? 'SQL de cuenta: el de la app'
          : 'SQL de cuenta: $ruta');
    }
  }

  /// En Android el selector entrega una copia temporal: se trae a la app
  /// para que la ruta siga existiendo después.
  Future<String> _rutaEstable(String ruta) async {
    if (!Platform.isAndroid) return ruta;
    final dir = await getApplicationSupportDirectory();
    final destino = '${dir.path}/sql_cuenta/cuenta_importada.db';
    final f = File(destino);
    await f.parent.create(recursive: true);
    await File(ruta).copy(destino);
    return destino;
  }

  Future<void> _elegirSql() async {
    try {
      final r = await FilePicker.platform.pickFiles(
        dialogTitle: 'Elegí el SQL de cuenta',
        type: FileType.any,
      );
      final ruta = r?.files.single.path;
      if (ruta == null) return;
      await _aplicarSql(await _rutaEstable(ruta));
    } catch (e) {
      if (mounted) setState(() => _estado = 'No se pudo elegir: $e');
    }
  }

  Future<void> _copiarSql() async {
    try {
      final fecha = DateTime.now()
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final nombre = 'lmmlab_sql_$fecha.db';

      if (Platform.isAndroid) {
        // SAF: vos elegís la carpeta (Descargas, Documentos, la que sea).
        // No hace falta ningún permiso de almacenamiento.
        final origen = await AppDb.rutaDb();
        final bytes = Uint8List.fromList(await File(origen).readAsBytes());
        final destino = await FilePicker.platform.saveFile(
          dialogTitle: 'Guardar copia en Descargas, Documentos…',
          fileName: nombre,
          bytes: bytes,
        );
        if (destino == null) return;
        if (mounted) setState(() => _estado = 'Copia guardada');
        return;
      }

      final donde = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Copiar mi SQL a…'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'descargas'),
              child: const Text('Descargas'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'documentos'),
              child: const Text('Documentos'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'otra'),
              child: const Text('Otra carpeta…'),
            ),
          ],
        ),
      );
      if (donde == null) return;

      String? carpeta;
      if (donde == 'descargas') {
        carpeta = (await getDownloadsDirectory())?.path;
      } else if (donde == 'documentos') {
        carpeta = (await getApplicationDocumentsDirectory()).path;
      } else {
        carpeta = await FilePicker.platform.getDirectoryPath(
          dialogTitle: 'Elegí la carpeta',
        );
      }
      if (carpeta == null) return;

      final destino =
          await AppDb.copiarA('$carpeta${Platform.pathSeparator}$nombre');
      if (mounted) setState(() => _estado = 'Copia en $destino');
    } catch (e) {
      if (mounted) setState(() => _estado = 'No se pudo copiar: $e');
    }
  }

  Widget _seccionSql() {
    final ruta = AppDb.rutaAlterna.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('SQL de cuenta',
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(
        ruta.isEmpty ? 'Abriendo: el SQL de la app' : 'Abriendo: $ruta',
        style: const TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          onPressed: _elegirSql,
          icon: const Icon(Icons.folder_open_rounded),
          label: const Text('Elegir otro SQL…'),
        ),
        if (ruta.isNotEmpty)
          TextButton.icon(
            onPressed: () => _aplicarSql(''),
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Usar el de la app'),
          ),
        OutlinedButton.icon(
          onPressed: _copiarSql,
          icon: const Icon(Icons.save_alt_rounded),
          label: const Text('Copiar mi SQL…'),
        ),
      ]),
      if (Platform.isAndroid)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'En Android elegís la carpeta al guardar (no pide permisos). '
            'Un SQL elegido desde afuera se copia dentro de la app.',
            style: TextStyle(fontSize: 11),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Ajustes',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
          'Modelo, HF, Kaggle y Colab van por separado, '
          'cada uno con su guardado.',
          style: TextStyle(fontSize: 12)),
      const SizedBox(height: 16),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Modelo (API)',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 4),
                    const Text(
                        'Proveedor compatible con OpenAI (OpenRouter free, Groq, Ollama…).',
                        style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 8),
                    const Text('Modelo en uso / a editar:',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    DropdownButton<String>(
                      value: _sel?.id,
                      isExpanded: true,
                      items: [
                        for (final e in _a.perfiles)
                          DropdownMenuItem(
                              value: e.id,
                              child: Text(
                                  e.modelo.isEmpty
                                      ? e.nombre
                                      : '${e.nombre} · ${e.modelo}',
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _cargarPerfil(v));
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _nombre,
                      decoration: const InputDecoration(
                          labelText: 'Nombre del perfil',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _base,
                      decoration: const InputDecoration(
                          labelText: 'Base URL',
                          hintText: 'https://openrouter.ai/api/v1',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _modelo,
                      decoration: const InputDecoration(
                          labelText: 'Modelo',
                          hintText: 'meta-llama/llama-3.3-70b-instruct:free',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 8),
                    const Text('Claves guardadas (tocá una):',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    if (_a.clavesGuardadas.isEmpty)
                      const Text(
                          'Sin claves guardadas. Agregá una abajo: '
                          'después le añadís modelos a esa clave.',
                          style: TextStyle(fontSize: 12))
                    else
                      for (final c in _a.clavesGuardadas)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.key_rounded, size: 20),
                          title: Text(
                              c.nombre.isEmpty
                                  ? _mask(c.valor)
                                  : '${c.nombre} · ${_mask(c.valor)}',
                              style:
                                  const TextStyle(fontFamily: 'monospace')),
                          subtitle: Text(
                              'en ${_a.usosDeClave(c.valor)} modelo(s) — tocá: añadir modelo / editar / borrar'),
                          trailing:
                              const Icon(Icons.chevron_right_rounded, size: 20),
                          onTap: () => _accionesClave(c),
                        ),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _nuevaClavePool,
                          obscureText: true,
                          decoration: const InputDecoration(
                              labelText: 'Clave para guardar (ej. OpenRouter)',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                          onPressed: _agregarClavePool,
                          child: const Text('Guardar clave')),
                    ]),
                    const SizedBox(height: 8),
                    const Divider(height: 16),
                    const Text('Claves de este modelo:',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    if (_sel == null || _sel!.apiKeys.isEmpty)
                      const Text('Sin claves. Agregá la primera abajo.',
                          style: TextStyle(fontSize: 12))
                    else
                      for (var i = 0; i < _sel!.apiKeys.length; i++)
                        ListTile(
                          dense: true,
                          leading: Icon(
                              _sel!.activa == i
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 20),
                          title: Text(
                              '••••${_sel!.apiKeys[i].length > 4 ? _sel!.apiKeys[i].substring(_sel!.apiKeys[i].length - 4) : _sel!.apiKeys[i]}',
                              style: const TextStyle(fontFamily: 'monospace')),
                          subtitle: Text(_sel!.activa == i
                              ? 'en uso — tocá otra para rotar'
                              : 'tocá para usar'),
                          trailing: IconButton(
                            tooltip: 'Quitar clave',
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 20),
                            onPressed: () => _quitarKey(i),
                          ),
                          onTap: () => _usarKey(i),
                        ),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _nuevaKey,
                          obscureText: true,
                          decoration: const InputDecoration(
                              labelText: 'Nueva clave API',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                          onPressed: _agregarKey, child: const Text('Agregar')),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                        onPressed: _guardarModelo,
                        icon: const Icon(Icons.save_rounded),
                        label: const Text('Guardar modelos'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _nuevoModelo,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Añadir modelo'),
                      ),
                      TextButton.icon(
                        onPressed:
                            _a.perfiles.length <= 1 ? null : _eliminarModelo,
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Eliminar este modelo'),
                      ),
                    ]),
                  ]))),
      const SizedBox(height: 16),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Hugging Face',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _hfToken,
                      obscureText: true,
                      decoration: const InputDecoration(
                          labelText: 'Token de Hugging Face',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _guardarHf,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Guardar HF'),
                    ),
                  ]))),
      const SizedBox(height: 16),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Kaggle (cuenta aparte)',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 4),
                    const Text(
                        'Sólo la cuenta de Kaggle: usuario y token. Nada de modelo/API acá.',
                        style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _kaggleUser,
                          decoration: const InputDecoration(
                              labelText: 'Kaggle usuario',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _kaggleKey,
                          obscureText: true,
                          decoration: const InputDecoration(
                              labelText: 'Kaggle key / KGAT',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _guardarKaggle,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Guardar Kaggle'),
                    ),
                    const SizedBox(height: 8),
                    Text(_estado, style: const TextStyle(fontSize: 12)),
                  ]))),
      const SizedBox(height: 16),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Apariencia',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    _seccionTema(),
                  ]))),
      const SizedBox(height: 16),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Colab (cuenta aparte)',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 4),
                    const Text(
                        'La sesión de Google se inicia desde la pestaña Colab. '
                        'Esto es el archivo SQL de esa cuenta.',
                        style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 8),
                    _seccionSql(),
                  ]))),
    ]);
  }
}
