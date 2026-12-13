import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/notificaciones/notificador.dart';
import '../../services/app_db.dart';
import '../../services/settings.dart';
import '../ajustes_api.dart';
import '../widgets/barra_superior.dart';

class AjustesPantalla extends StatefulWidget {
  final bool encabezadoExterno;
  const AjustesPantalla({super.key, this.encabezadoExterno = false});

  @override
  State<AjustesPantalla> createState() => AjustesPantallaState();
}

/// Un proveedor de API con su tarjeta propia: una clave, varios
/// modelos debajo (guía de Ajustes). Nada de tarjeta genérica.
class _Proveedor {
  final String nombre;
  final String baseUrl;
  final IconData icono;
  final Color color;
  final String info;
  final List<PerfilModelo> perfiles;
  const _Proveedor(this.nombre, this.baseUrl, this.icono, this.color, this.info,
      this.perfiles);

  String get clave {
    for (final p in perfiles) {
      if (p.apiKeyActiva.isNotEmpty) return p.apiKeyActiva;
    }
    return '';
  }
}

class AjustesPantallaState extends State<AjustesPantalla> {
  final cambios = ValueNotifier<int>(0);
  final _scroll = ScrollController();
  int _pestana = 0;

  void _irA(int i, double offset) {
    setState(() => _pestana = i);
    cambios.value++;
    if (_scroll.hasClients) {
      _scroll.animateTo(offset.clamp(0, _scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut);
    }
  }

  Widget encabezado(BuildContext context) => BarraSuperiorSeccion(
        seccion: 'Ajustes',
        pestanas: [
          ('Proveedores', _pestana == 0, () => _irA(0, 0)),
          ('Kaggle', _pestana == 1, () => _irA(1, 1150)),
          ('Colab', _pestana == 2, () => _irA(2, 1550)),
          ('Tema', _pestana == 3, () => _irA(3, 1950)),
        ],
      );

  final _clavesProveedor = <String, TextEditingController>{};
  final _hfToken = TextEditingController();
  final _kaggleUser = TextEditingController();
  final _kaggleKey = TextEditingController();
  final _colabId = TextEditingController();
  final _colabSecret = TextEditingController();
  String _estado = '';

  AjustesApi get _a => AjustesApi.instancia;

  /// Aviso visible de guardado/error: estado en pantalla + snackbar,
  /// nunca con secretos en claro.
  void _avisar(String mensaje) {
    if (!mounted) return;
    setState(() => _estado = mensaje);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  TextEditingController _ctrlClave(_Proveedor p) =>
      _clavesProveedor.putIfAbsent(p.baseUrl, TextEditingController.new);

  void _temaCambio() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    Settings.instance.addListener(_temaCambio);
    final a = AjustesApi.instancia;
    _hfToken.text = a.hfToken;
    _kaggleUser.text = a.kaggleUser;
    _kaggleKey.text = a.kaggleKey;
    _colabId.text = Settings.instance.colabClientId;
    _colabSecret.text = Settings.instance.colabClientSecret;
  }

  @override
  void dispose() {
    Settings.instance.removeListener(_temaCambio);
    for (final c in _clavesProveedor.values) {
      c.dispose();
    }
    _hfToken.dispose();
    _kaggleUser.dispose();
    _kaggleKey.dispose();
    _colabId.dispose();
    _colabSecret.dispose();
    super.dispose();
  }

  // ---------------------------------------------------- proveedores

  static String _mask(String v) =>
      '••••${v.length > 4 ? v.substring(v.length - 4) : v}';

  /// OpenRouter y Groq siempre, con su tarjeta; cualquier otro
  /// proveedor guardado suma la suya (agrupado por base URL).
  List<_Proveedor> get _proveedores {
    bool es(PerfilModelo p, String host) => p.baseUrl.contains(host);
    final lista = <_Proveedor>[
      _Proveedor(
          'OpenRouter',
          'https://openrouter.ai/api/v1',
          Icons.hub_outlined,
          const Color(0xFF7C6BD9),
          'Una clave de OpenRouter permite usar múltiples modelos. '
              'Seleccioná el modelo activo a continuación.',
          [
            for (final p in _a.perfiles)
              if (es(p, 'openrouter.ai')) p
          ]),
      _Proveedor(
          'Groq',
          'https://api.groq.com/openai/v1',
          Icons.bolt_rounded,
          const Color(0xFF3FA46A),
          'Groq ofrece inferencia ultrarrápida para modelos compatibles. '
              'Seleccioná el modelo activo a continuación.',
          [
            for (final p in _a.perfiles)
              if (es(p, 'groq.com')) p
          ]),
    ];
    final otros = <String, List<PerfilModelo>>{};
    for (final p in _a.perfiles) {
      if (es(p, 'openrouter.ai') || es(p, 'groq.com')) continue;
      otros.putIfAbsent(p.baseUrl, () => []).add(p);
    }
    for (final e in otros.entries) {
      final nombre = e.value.first.nombre;
      lista.add(_Proveedor(
          nombre.isEmpty || nombre == 'Proveedor'
              ? (Uri.tryParse(e.key)?.host ?? e.key)
              : nombre,
          e.key,
          Icons.api_rounded,
          const Color(0xFF4C8DFF),
          'Una clave de este proveedor permite usar múltiples modelos. '
          'Seleccioná el modelo activo a continuación.',
          e.value));
    }
    return lista;
  }

  Future<void> _guardarClaveProveedor(_Proveedor prov) async {
    final v = _ctrlClave(prov).text.trim();
    if (v.isEmpty) {
      _avisar(prov.clave.isEmpty
          ? 'Falta la clave de ${prov.nombre}: pegala y tocá Guardar'
          : 'La clave de ${prov.nombre} ya está guardada (${_mask(prov.clave)})');
      return;
    }
    if (prov.perfiles.isEmpty) {
      _a.perfiles.add(PerfilModelo(
          id: 'm${DateTime.now().millisecondsSinceEpoch}',
          nombre: prov.nombre,
          baseUrl: prov.baseUrl,
          modelo: '',
          apiKeys: [v]));
    } else {
      // Una clave para todos los modelos del proveedor; las claves
      // anteriores quedan de reserva detrás de la nueva.
      for (final p in prov.perfiles) {
        p.apiKeys = [v, ...p.apiKeys.where((k) => k != v)];
        p.activa = 0;
      }
    }
    _a.agregarClave(v, nombre: prov.nombre);
    try {
      await _a.guardar();
    } catch (e) {
      _avisar('No se pudo guardar la clave de ${prov.nombre}: $e');
      return;
    }
    if (mounted) {
      _ctrlClave(prov).clear();
      _avisar('Guardado: clave de ${prov.nombre} (${_mask(v)})');
    }
  }

  Future<void> _elegirModelo(PerfilModelo p) async {
    _a.perfilActivoId = p.id;
    await _a.guardar();
    if (mounted) {
      _avisar(p.modelo.isEmpty
          ? 'Modelo activo sin nombre: completalo con el lápiz'
          : 'Guardado: modelo activo ${p.nombre} / ${p.modelo}');
    }
  }

  Future<String?> _pedirTexto(String titulo, String etiqueta,
      {String inicial = '', String pista = ''}) async {
    final c = TextEditingController(text: inicial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(labelText: etiqueta, hintText: pista)),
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
    final v = c.text.trim();
    c.dispose();
    return ok == true ? v : null;
  }

  Future<void> _agregarModelo(_Proveedor prov) async {
    final modelo = await _pedirTexto('Agregar modelo con esta key', 'Modelo',
        pista: 'ej. llama-3.3-70b-versatile');
    if (modelo == null || modelo.isEmpty || !mounted) return;
    final p = PerfilModelo(
        id: 'm${DateTime.now().millisecondsSinceEpoch}',
        nombre: prov.nombre,
        baseUrl: prov.baseUrl,
        modelo: modelo,
        apiKeys: prov.clave.isEmpty ? null : [prov.clave]);
    _a.perfiles.add(p);
    _a.perfilActivoId = p.id;
    await _a.guardar();
    if (mounted) {
      _avisar(prov.clave.isEmpty
          ? 'Guardado: modelo $modelo en ${prov.nombre}, falta su clave'
          : 'Guardado: modelo $modelo en ${prov.nombre} y activo');
    }
  }

  Future<void> _editarModelo(PerfilModelo p) async {
    final modelo =
        await _pedirTexto('Editar modelo', 'Modelo', inicial: p.modelo);
    if (modelo == null || !mounted) return;
    p.modelo = modelo;
    await _a.guardar();
    if (mounted) _avisar('Guardado: modelo $modelo');
  }

  Future<void> _borrarModelo(PerfilModelo p) async {
    if (_a.perfiles.length <= 1) return;
    _a.perfiles.remove(p);
    if (_a.perfilActivoId == p.id) _a.perfilActivoId = _a.perfiles.first.id;
    await _a.guardar();
    if (mounted) _avisar('Guardado: modelo eliminado');
  }

  Future<void> _agregarApi() async {
    final nombreC = TextEditingController();
    final baseC = TextEditingController();
    final claveC = TextEditingController();
    final modeloC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Agregar API'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: nombreC,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: 'Nombre del proveedor', hintText: 'ej. Ollama')),
          TextField(
              controller: baseC,
              decoration: const InputDecoration(
                  labelText: 'Base URL', hintText: 'https://…/v1')),
          TextField(
              controller: claveC,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Clave de API')),
          TextField(
              controller: modeloC,
              decoration: const InputDecoration(labelText: 'Modelo')),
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
      final base = baseC.text.trim();
      if (base.isEmpty) {
        _avisar('Falta la base URL del proveedor: no se guardó');
      } else {
        final clave = claveC.text.trim();
        final p = PerfilModelo(
            id: 'm${DateTime.now().millisecondsSinceEpoch}',
            nombre:
                nombreC.text.trim().isEmpty ? 'Proveedor' : nombreC.text.trim(),
            baseUrl: base,
            modelo: modeloC.text.trim(),
            apiKeys: clave.isEmpty ? null : [clave]);
        _a.perfiles.add(p);
        if (clave.isNotEmpty) _a.agregarClave(clave, nombre: p.nombre);
        await _a.guardar();
        if (mounted) {
          _avisar('Guardado: API ${p.nombre}'
              '${p.modelo.isEmpty ? '' : ' / ${p.modelo}'}');
        }
      }
    }
    nombreC.dispose();
    baseC.dispose();
    claveC.dispose();
    modeloC.dispose();
  }

  /// Claves guardadas que no usa ningún modelo (de la pantalla
  /// anterior): no quedan varadas, se les puede añadir un modelo.
  List<ClaveApi> get _clavesSinProveedor => [
        for (final c in _a.clavesGuardadas)
          if (_a.usosDeClave(c.valor) == 0) c
      ];

  void _crearModeloConClave(ClaveApi c) {
    final p = PerfilModelo(
      id: 'm${DateTime.now().millisecondsSinceEpoch}',
      nombre: c.nombre.isEmpty ? 'Proveedor' : c.nombre,
      baseUrl: 'https://openrouter.ai/api/v1',
      modelo: '',
      apiKeys: [c.valor],
    );
    setState(() {
      _a.perfiles.add(p);
      _estado = 'Modelo añadido a la clave ${_mask(c.valor)}: '
          'completá su nombre con el lápiz.';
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
              decoration:
                  const InputDecoration(labelText: 'Nombre (opcional)')),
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
      setState(
          () => _a.editarClave(c.id, nombre: nombreC.text, valor: valorC.text));
      try {
        await _a.guardar();
        _avisar('Guardado: clave ${c.nombre.isEmpty ? _mask(c.valor) : c.nombre}');
      } catch (e) {
        _avisar('No se pudo guardar la clave: $e');
      }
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
            subtitle: const Text('sin proveedor asignado'),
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
                _estado = 'Clave borrada';
              });
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _guardarHf() async {
    final token = _hfToken.text.trim();
    if (token.isEmpty) {
      _avisar('Falta el token de Hugging Face: no se guardó');
      return;
    }
    AjustesApi.instancia.hfToken = token;
    try {
      await AjustesApi.instancia.guardar();
      _avisar('Guardado: token de Hugging Face');
    } catch (e) {
      _avisar('No se pudo guardar el token de Hugging Face: $e');
    }
  }

  Future<void> _guardarKaggle() async {
    final usuario = _kaggleUser.text.trim();
    final clave = _kaggleKey.text.trim();
    if (usuario.isEmpty || clave.isEmpty) {
      _avisar('Falta ${usuario.isEmpty ? 'el usuario' : 'la API key'} '
          'de Kaggle: no se guardó');
      return;
    }
    AjustesApi.instancia
      ..kaggleUser = usuario
      ..kaggleKey = clave;
    try {
      await AjustesApi.instancia.guardar();
      _avisar('Guardado: Kaggle ($usuario)');
    } catch (e) {
      _avisar('No se pudo guardar Kaggle: $e');
    }
  }

  /// Llaves OAuth de Colab (guía: «Secret / token de acceso»). El
  /// OAuth de Google necesita el par Client ID + secret: se guardan
  /// juntos y cifrados en Settings, o ninguno (vacío = sin llaves
  /// propias). Uno solo no se guarda, porque no serviría.
  Future<void> _guardarColab() async {
    final id = _colabId.text.trim();
    final secret = _colabSecret.text.trim();
    if (id.isEmpty != secret.isEmpty) {
      _avisar(
          'Colab necesita Client ID y secret juntos (o los dos vacíos): '
          'no se guardó');
      return;
    }
    Settings.instance
      ..colabClientId = id
      ..colabClientSecret = secret;
    try {
      await Settings.instance.save();
      _avisar(id.isEmpty
          ? 'Guardado: llaves de Colab borradas'
          : 'Guardado: Colab (secret ${_mask(secret)})');
    } catch (e) {
      _avisar('No se pudo guardar Colab: $e');
    }
  }

  // ---------------------------------------------------------------- tema

  Widget _seccionTema() {
    final s = Settings.instance;
    Widget tarjeta(
        String valor, String titulo, String detalle, IconData icono) {
      final sel = s.tema == valor;
      return Expanded(
        child: InkWell(
          onTap: () async {
            await s.setTema(valor);
            _avisar('Guardado: tema $titulo');
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: sel
                      ? const Color(0xFF4C8DFF)
                      : Theme.of(context).dividerColor,
                  width: sel ? 1.6 : 1),
              color:
                  sel ? const Color(0xFF4C8DFF).withValues(alpha: 0.12) : null,
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icono, size: 22),
                const SizedBox(width: 8),
                Text(titulo,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(width: 6),
                Icon(Icons.circle,
                    size: 10,
                    color: sel ? const Color(0xFF4C8DFF) : Colors.grey),
              ]),
              const SizedBox(height: 6),
              Text(detalle, style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Tema',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
      const SizedBox(height: 2),
      const Text('Apariencia de la interfaz', style: TextStyle(fontSize: 13)),
      const SizedBox(height: 10),
      Row(children: [
        tarjeta('oscuro', 'Oscuro', 'Tema oscuro (actual)',
            Icons.dark_mode_outlined),
        const SizedBox(width: 12),
        tarjeta('claro', 'Claro', 'Tema claro', Icons.light_mode_outlined),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        ChoiceChip(
          label: const Text('Sistema'),
          selected: s.tema == 'sistema',
          onSelected: (_) => s.setTema('sistema'),
        ),
        OutlinedButton.icon(
          onPressed: () =>
              Notificador.crear().mostrar('lmmlab', 'Notificación de prueba'),
          icon: const Icon(Icons.notifications_active_rounded, size: 18),
          label: const Text('Probar notificación'),
        ),
      ]),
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

  // ---------------------------------------------------------- vista

  static const _azul = Color(0xFF2563EB);

  Widget _botonGuardar(VoidCallback onPressed) => FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
            backgroundColor: _azul,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        child: const Text('Guardar',
            style: TextStyle(fontWeight: FontWeight.bold)),
      );

  /// Tarjeta como la guía: borde fino y esquinas de 12.
  Widget _tarjeta(Widget hijo) => Card(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Theme.of(context).dividerColor)),
        child: hijo,
      );

  /// Campo oscuro relleno como la guía (sin borde claro).
  InputDecoration _campo(String pista) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final borde = OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
            color: oscuro ? Colors.white12 : Theme.of(context).dividerColor));
    return InputDecoration(
      hintText: pista,
      filled: oscuro,
      fillColor: oscuro ? const Color(0xFF0B0D14) : null,
      border: borde,
      enabledBorder: borde,
      focusedBorder: borde.copyWith(
          borderSide: const BorderSide(color: _azul, width: 1.4)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }

  ButtonStyle get _bordeAzul => OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF6EA8FF),
        side: const BorderSide(color: Color(0xFF2F6BFF)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      );

  Widget _encabezadoProveedor(_Proveedor prov) => Row(children: [
        Icon(prov.icono, size: 30, color: prov.color),
        const SizedBox(width: 10),
        Text(prov.nombre,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
              color: prov.color.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(8)),
          child: Text(prov.nombre,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
        ),
      ]);

  Widget _tarjetaProveedor(_Proveedor prov) {
    final activoId = _a.perfilActivoId;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _tarjeta(
        Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _encabezadoProveedor(prov),
            const SizedBox(height: 4),
            const Padding(
              padding: EdgeInsets.only(left: 40),
              child: Text('Clave de API:', style: TextStyle(fontSize: 13)),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctrlClave(prov),
                  obscureText: true,
                  decoration: _campo(prov.clave.isEmpty
                      ? 'Clave de ${prov.nombre}'
                      : _mask(prov.clave)),
                ),
              ),
              const SizedBox(width: 10),
              _botonGuardar(() => _guardarClaveProveedor(prov)),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.info_outline_rounded, size: 16),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(prov.info, style: const TextStyle(fontSize: 12))),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      _tarjeta(
        Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Modelos disponibles con esta clave:',
                style: TextStyle(fontSize: 14)),
            const SizedBox(height: 6),
            if (prov.perfiles.isEmpty)
              const Text('Sin modelos todavía.', style: TextStyle(fontSize: 12))
            else
              for (final perfil in prov.perfiles)
                InkWell(
                  onTap: () => _elegirModelo(perfil),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Icon(
                          perfil.id == activoId
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color: perfil.id == activoId ? _azul : null),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                            perfil.modelo.isEmpty
                                ? 'Sin modelo definido'
                                : perfil.modelo,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        tooltip: 'Editar modelo',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _editarModelo(perfil),
                      ),
                      if (_a.perfiles.length > 1)
                        IconButton(
                          tooltip: 'Eliminar modelo',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 18),
                          onPressed: () => _borrarModelo(perfil),
                        ),
                    ]),
                  ),
                ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: _bordeAzul,
              onPressed: () => _agregarModelo(prov),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Agregar modelo con esta key'),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _tarjetaCuenta({
    required String nombre,
    required IconData icono,
    required Color color,
    required List<Widget> hijos,
  }) =>
      _tarjeta(
        Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _encabezadoProveedor(
                _Proveedor(nombre, '', icono, color, '', const [])),
            const SizedBox(height: 8),
            ...hijos,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final sinProveedor = _clavesSinProveedor;
    return ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Ajustes',
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
                'Configurá las claves de API y preferencias para los '
                'servicios conectados',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            const Text(
                'Tus claves se almacenan de forma segura y solo se usan '
                'para ejecutar modelos en LLMLab.',
                style: TextStyle(fontSize: 13)),
            if (_estado.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_estado, style: const TextStyle(fontSize: 12, color: _azul)),
            ],
            const SizedBox(height: 16),
            for (final prov in _proveedores) ...[
              _tarjetaProveedor(prov),
              const SizedBox(height: 16),
            ],
            Center(
              child: OutlinedButton.icon(
                onPressed: _agregarApi,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar API'),
                style: _bordeAzul.copyWith(
                    padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 26, vertical: 16)),
                    textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              ),
            ),
            if (sinProveedor.isNotEmpty) ...[
              const SizedBox(height: 16),
              _tarjeta(
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Claves guardadas sin proveedor',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        for (final c in sinProveedor)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.key_rounded, size: 20),
                            title: Text(
                                c.nombre.isEmpty
                                    ? _mask(c.valor)
                                    : '${c.nombre} · ${_mask(c.valor)}',
                                style:
                                    const TextStyle(fontFamily: 'monospace')),
                            trailing: const Icon(Icons.chevron_right_rounded,
                                size: 20),
                            onTap: () => _accionesClave(c),
                          ),
                      ]),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _tarjetaCuenta(
              nombre: 'Hugging Face',
              icono: Icons.face_retouching_natural_rounded,
              color: const Color(0xFFFF9D00),
              hijos: [
                const Text('Token:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _hfToken,
                      obscureText: true,
                      decoration: _campo('Token de Hugging Face'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _botonGuardar(_guardarHf),
                ]),
              ],
            ),
            const SizedBox(height: 16),
            _tarjetaCuenta(
              nombre: 'Kaggle',
              icono: Icons.emoji_events_outlined,
              color: const Color(0xFF20BEFF),
              hijos: [
                const Text('Clave de API:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 6),
                const Text('Usuario:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                TextField(
                  controller: _kaggleUser,
                  decoration: _campo('tu-usuario-kaggle'),
                ),
                const SizedBox(height: 8),
                const Text('API key:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _kaggleKey,
                      obscureText: true,
                      decoration: _campo('••••••••••••••••'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _botonGuardar(_guardarKaggle),
                ]),
                const SizedBox(height: 8),
                const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                            'La API key de Kaggle permite descargar datasets '
                            'y competir en competiciones desde LLMLab.',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ]),
              ],
            ),
            const SizedBox(height: 16),
            _tarjetaCuenta(
              nombre: 'Colab',
              icono: Icons.cloud_outlined,
              color: const Color(0xFFF9AB00),
              hijos: [
                const Text('Client ID:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                TextField(
                  controller: _colabId,
                  decoration: _campo('tu-client-id.apps.googleusercontent.com'),
                ),
                const SizedBox(height: 8),
                const Text('Secret / token de acceso:',
                    style: TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _colabSecret,
                      obscureText: true,
                      decoration: _campo('••••••••••••••••'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _botonGuardar(_guardarColab),
                ]),
                const SizedBox(height: 8),
                const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                            'El token de Colab permite ejecutar cuadernos y '
                            'recursos de cómputo en Google Colab. La sesión '
                            'de Google se inicia desde la pestaña Colab.',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ]),
                const SizedBox(height: 12),
                const Text('Archivo SQL de esa cuenta:',
                    style: TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                _seccionSql(),
              ],
            ),
            const SizedBox(height: 20),
            _seccionTema(),
          ]),
        ),
      ),
    ]);
  }
}
