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
  final _base = TextEditingController();
  final _modelo = TextEditingController();
  final _apiKey = TextEditingController();
  final _hfToken = TextEditingController();
  final _kaggleUser = TextEditingController();
  final _kaggleKey = TextEditingController();
  String _estado = '';

  @override
  void initState() {
    super.initState();
    final a = AjustesApi.instancia;
    _base.text = a.baseUrl;
    _modelo.text = a.modelo;
    _apiKey.text = a.apiKey;
    _hfToken.text = a.hfToken;
    _kaggleUser.text = a.kaggleUser;
    _kaggleKey.text = a.kaggleKey;
  }

  @override
  void dispose() {
    _base.dispose();
    _modelo.dispose();
    _apiKey.dispose();
    _hfToken.dispose();
    _kaggleUser.dispose();
    _kaggleKey.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final a = AjustesApi.instancia;
    a
      ..baseUrl = _base.text.trim()
      ..modelo = _modelo.text.trim()
      ..apiKey = _apiKey.text.trim()
      ..hfToken = _hfToken.text.trim()
      ..kaggleUser = _kaggleUser.text.trim()
      ..kaggleKey = _kaggleKey.text.trim();
    await a.guardar();
    if (mounted) setState(() => _estado = 'Guardado');
  }

  // ---------------------------------------------------------------- tema

  Widget _seccionTema() {
    final s = Settings.instance;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Apariencia',
          style: TextStyle(fontWeight: FontWeight.bold)),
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
          'Proveedor compatible con OpenAI (OpenRouter free, Groq, Ollama…).',
          style: TextStyle(fontSize: 12)),
      const SizedBox(height: 12),
      Row(children: [
        const Text('Tema: '),
        const SizedBox(width: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'sistema', label: Text('Sistema')),
            ButtonSegment(value: 'claro', label: Text('Claro')),
            ButtonSegment(value: 'oscuro', label: Text('Oscuro')),
          ],
          selected: {Settings.instance.tema},
          showSelectedIcon: false,
          onSelectionChanged: (s) => Settings.instance.setTema(s.first),
        ),
      ]),
      const SizedBox(height: 12),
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
      TextField(
        controller: _apiKey,
        obscureText: true,
        decoration: const InputDecoration(
            labelText: 'API key',
            border: OutlineInputBorder(),
            isDense: true),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _hfToken,
        obscureText: true,
        decoration: const InputDecoration(
            labelText: 'Token de Hugging Face (descargas/subidas)',
            border: OutlineInputBorder(),
            isDense: true),
      ),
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
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _guardar,
          icon: const Icon(Icons.save_rounded),
          label: const Text('Guardar'),
        ),
        OutlinedButton.icon(
          onPressed: () =>
              Notificador.crear().mostrar('lmmlab', 'Notificación de prueba'),
          icon: const Icon(Icons.notifications_active_rounded),
          label: const Text('Probar notificación'),
        ),
      ]),
      const SizedBox(height: 8),
      Text(_estado, style: const TextStyle(fontSize: 12)),
      const Divider(height: 32),
      _seccionTema(),
      const Divider(height: 32),
      _seccionSql(),
    ]);
  }
}
