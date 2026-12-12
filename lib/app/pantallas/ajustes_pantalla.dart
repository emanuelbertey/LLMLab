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

  void _nuevoModelo() {
    final p = PerfilModelo(
      id: 'm${DateTime.now().millisecondsSinceEpoch}',
      nombre: 'Nuevo modelo',
      baseUrl: 'https://openrouter.ai/api/v1',
      modelo: '',
    );
    setState(() {
      _a.perfiles.add(p);
      _cargarPerfil(p.id);
      _estado = 'Modelo nuevo creado (tocá Guardar modelos)';
    });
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
                        label: const Text('Nuevo modelo'),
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
