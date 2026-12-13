import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dataset/ejemplos_generacion.dart';
import '../../dataset/generador.dart';
import '../../dataset/modelo.dart';
import '../../dataset/parseo_flujo.dart';
import '../../dataset/repositorio.dart';
import '../../translate/proveedor.dart';
import '../../translate/proveedor_openai.dart';
import '../ajustes_api.dart';
import '../i18n.dart';
import '../widgets/barra_superior.dart';
import '../widgets/comunes.dart';

/// Generación sintética por pestañas:
/// - **Crear**: tus listas y plantillas (sin modelo o con API). El
///   pedido al modelo se deriva de instrucción+entrada de cada fila.
/// - **Chat**: conversaciones por bloques role/content, guardadas como
///   `{"messages": [...]}`.
/// - **Ejemplos**: presets especializados que cargan la pestaña Crear.
/// - **Vista previa**: lo generado en memoria, antes de guardar.
/// Nada se escribe hasta "Guardar en disco..." con destino elegido.
class GenerarPantalla extends StatefulWidget {
  /// En escritorio la barra superior va a todo el ancho, arriba de la
  /// barra izquierda (como referencia_uno), y la dibuja la shell con
  /// [GenerarPantallaState.encabezado]. En móvil va dentro de la pantalla.
  final bool encabezadoExterno;

  /// Para el botón «Ir a Ajustes» del selector de modelo.
  final VoidCallback? onIrAAjustes;
  const GenerarPantalla(
      {super.key, this.encabezadoExterno = false, this.onIrAAjustes});

  @override
  State<GenerarPantalla> createState() => GenerarPantallaState();
}

/// Bloque de la cadena de diálogo: un `role` y su texto (con variables).
class _BloqueDialogo {
  String role;
  final TextEditingController texto;

  _BloqueDialogo(this.role, String inicial)
      : texto = TextEditingController(text: inicial);

  void dispose() => texto.dispose();
}

class GenerarPantallaState extends State<GenerarPantalla>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  int _cantidad = 5; // única cantidad, compartida Crear/Chat
  bool _usarModelo = false;
  bool _parseoJson = false;
  bool _corriendo = false;
  List<FilaDataset> _generadas = const [];
  // null = estado inicial (se traduce al mostrar, sigue el idioma).
  String? _estado;

  /// Avisa a la shell para redibujar el encabezado externo.
  final cambios = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    cambios.value++;
  }

  final _premisas = TextEditingController(text: premisasEjemplo.join('\n'));
  final _personajes = TextEditingController(text: personajesEjemplo.join('\n'));
  final _lugares = TextEditingController(text: lugaresEjemplo.join('\n'));
  final _instruccion = TextEditingController(text: instruccionDefecto);
  final _entrada = TextEditingController(text: entradaDefecto);
  final _salida = TextEditingController(text: salidaDefecto);
  // Parseo JSON: un bloque de entrada (variables) y otro de flujo.
  final _entradaJson = TextEditingController(text: '''
{
  "premisa": "Encontró una carta que no debía leer.",
  "personaje": "Mara",
  "lugar": "un pueblo junto al mar",
  "largas": 150
}''');
  final _flujoJson = TextEditingController(text: '''
{
  "instruction": "Escribe un cuento corto sobre: {premisa}",
  "input": "Personaje: {personaje}. Lugar: {lugar}.",
  "output": "{personaje} llegó a {lugar}. {premisa} Al final, todo cambiaría."
}''');
  // Cadena de diálogo por bloques (+), convertible a flujo JSON.
  final List<_BloqueDialogo> _bloques = [
    _BloqueDialogo('system', ''),
    _BloqueDialogo('user', '{premisa}'),
    _BloqueDialogo('assistant', '{salida}'),
  ];
  // Chat sintético: la orden va en system/user; el bloque assistant
  // es el formato de respuesta esperada (no se manda como orden ni
  // como mensaje previo, viaja como instrucción de formato).
  final List<_BloqueDialogo> _chat = [
    _BloqueDialogo(
        'system',
        'Generás datos sintéticos de entrenamiento. Respondé solo con '
            'un objeto JSON válido, sin markdown, con los campos '
            'instruction, input y output.'),
    _BloqueDialogo(
        'user',
        'Creá un ejemplo de entrenamiento sobre esta premisa: {premisa} '
            'Personaje: {personaje}. Lugar: {lugar}. La instruction '
            'debe pedir una tarea clara, input dar el contexto y '
            'output ser la respuesta completa y útil.'),
    _BloqueDialogo(
        'assistant',
        '{"instruction": "Escribí un cuento corto con la premisa dada", '
            '"input": "Premisa: encontró una carta que no debía leer. '
            'Personaje: Mara. Lugar: un pueblo junto al mar.", '
            '"output": "Mara encontró la carta bajo la puerta..."}'),
  ];
  bool _guardandoChat = false;
  bool _enviando = false;
  // Vista previa de variables: sustituye {premisa}/{personaje}/{lugar}
  // por la primera línea de las listas de Crear en el JSON mostrado.
  bool _vistaVariables = false;
  // De qué modo salieron las filas de Vista previa.
  String _ultimoModo = '';
  // Registro de la sesión: cuántas filas, con qué y desde dónde.
  final List<String> _registroGeneracion = [];

  void _registrar(int filas, String modo, {int descartadas = 0}) {
    final ahora = DateTime.now();
    final hh = ahora.hour.toString().padLeft(2, '0');
    final mm = ahora.minute.toString().padLeft(2, '0');
    _registroGeneracion.insert(
        0,
        t('generar.registro_linea', {
              'hora': '$hh:$mm',
              'n': filas,
              'total': _generadas.length,
              'modo': modo,
            }) +
            (descartadas > 0
                ? t('generar.registro_descartadas', {'n': descartadas})
                : ''));
  }

  // Reglas que debe cumplir la respuesta del modelo (una por línea).
  final _reglas = TextEditingController();
  // Pedido manual: prompt propio que se antepone a la conversación
  // (tono, calma, modo de respuesta…).
  final _promptPropio = TextEditingController(
      text: 'Respondé en español neutro, con tono cálido y calmado.');
  // Vista previa: índice de la fila que se está editando y su texto.
  int? _editando;
  final _editorTexto = TextEditingController();
  // Última respuesta del modelo y qué reglas cumplió.

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this)
      ..addListener(() {
        if (mounted) setState(() {});
      });
    for (final c in [
      _premisas,
      _personajes,
      _lugares,
      _instruccion,
      _entrada
    ]) {
      c.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final b in _chat) {
      b.dispose();
    }
    _reglas.dispose();
    _promptPropio.dispose();
    _editorTexto.dispose();
    _premisas.dispose();
    _personajes.dispose();
    _lugares.dispose();
    _instruccion.dispose();
    _entrada.dispose();
    _salida.dispose();
    _entradaJson.dispose();
    _flujoJson.dispose();
    for (final b in _bloques) {
      b.dispose();
    }
    super.dispose();
  }

  static List<String> _lineas(String texto) => texto
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  void _usarEjemplo(EjemploGeneracion e) {
    setState(() {
      _premisas.text = e.premisas.join('\n');
      _personajes.text = e.personajes.join('\n');
      _lugares.text = e.lugares.join('\n');
      _instruccion.text = e.instruccion;
      _entrada.text = e.entrada;
      _salida.text = e.salida;
      _estado = t('generar.ejemplo_cargado', {'nombre': e.nombre});
    });
    _tabs.animateTo(0);
  }

  /// Modo parseo JSON: variables de la entrada, cruzadas con las
  /// listas si las hay; cada fila sale de expandir el flujo.
  /// Con modelo, el pedido se deriva de instruction/input del flujo
  /// expandido y su texto pisa el output.
  Future<List<FilaDataset>> _filasDesdeFlujo(ProveedorOpenAI? proveedor,
      {bool usarApi = false}) async {
    final entrada = ParseoFlujo.parsearEntrada(_entradaJson.text);
    final flujo = _flujoJson.text.trim();
    if (flujo.isEmpty) throw FormatException(t('generar.flujo_json_vacio'));
    final premisas = _lineas(_premisas.text);
    final pers = _lineas(_personajes.text);
    final lugs = _lineas(_lugares.text);

    Map<String, Object?> varsPara(
        int i, String? premisa, String? personaje, String? lugar) {
      final vars = Map<String, Object?>.from(entrada);
      if (premisa != null) vars['premisa'] = premisa;
      if (personaje != null) vars['personaje'] = personaje;
      if (lugar != null) vars['lugar'] = lugar;
      vars['i'] = i;
      vars['largas'] = entrada['largas'] ?? 150;
      return vars;
    }

    if (usarApi) {
      final out = <FilaDataset>[];
      for (var i = 0; i < _cantidad; i++) {
        final vars = varsPara(
          i,
          premisas.isEmpty ? null : premisas[i % premisas.length],
          pers.isEmpty ? null : pers[i % pers.length],
          lugs.isEmpty ? null : lugs[i % lugs.length],
        );
        final base = ParseoFlujo.desdeFlujo(vars, flujo);
        final texto = await proveedor!.completar(
            pedidoAlModelo(
                instruccion: base.instruccion, entrada: base.entrada),
            temperatura: 0.8);
        out.add(ParseoFlujo.desdeFlujo(vars, flujo, salida: texto.trim()));
        if (mounted)
          setState(() => _estado = t('generar.generando_progreso',
              {'actual': i + 1, 'total': _cantidad}));
      }
      return out;
    }

    final combos = <({String? premisa, String? personaje, String? lugar})>[];
    final ps = premisas.isEmpty ? <String?>[null] : premisas;
    final pe = pers.isEmpty ? <String?>[null] : pers;
    final lu = lugs.isEmpty ? <String?>[null] : lugs;
    for (final l in lu) {
      for (final p in pe) {
        for (final s in ps) {
          combos.add((premisa: s, personaje: p, lugar: l));
        }
      }
    }
    final out = <FilaDataset>[];
    for (var i = 0; i < combos.length && i < _cantidad; i++) {
      final c = combos[i];
      out.add(ParseoFlujo.desdeFlujo(
          varsPara(i, c.premisa, c.personaje, c.lugar), flujo));
    }
    return out;
  }

  /// Cadena JSON construida con los bloques: {"messages": [...]}.
  Map<String, Object?> _cadenaActual() => {
        'messages': [
          for (final b in _bloques) {'role': b.role, 'content': b.texto.text}
        ]
      };

  String get _cadenaTexto =>
      const JsonEncoder.withIndent('  ').convert(_cadenaActual());

  /// Pega la cadena en el flujo: instruction = primer mensaje user,
  /// output = primer mensaje assistant, y `messages` completo.
  void _usarCadenaComoFlujo() {
    String contenidoDe(String role, String defecto) {
      for (final b in _bloques) {
        if (b.role == role && b.texto.text.trim().isNotEmpty) {
          return b.texto.text;
        }
      }
      return defecto;
    }

    final flujo = <String, Object?>{
      'instruction': contenidoDe('user', ''),
      'output': contenidoDe('assistant', '{salida}'),
      'messages': (_cadenaActual()['messages'] as List),
    };
    setState(() {
      _flujoJson.text = const JsonEncoder.withIndent('  ').convert(flujo);
      _estado = t('generar.flujo_cargado_cadena');
    });
  }

  /// Generates rows. With [conApi] (the separate button) it always goes
  /// through the model, even if the "Usar modelo (API)" switch is off.
  Future<void> _generar({bool conApi = false}) async {
    final usarApi = _usarModelo || conApi;
    if (!_parseoJson && _instruccion.text.trim().isEmpty) {
      setState(() => _estado = t('generar.plantilla_instruccion_vacia'));
      return;
    }
    ProveedorOpenAI? proveedor;
    if (usarApi) {
      final cfg = AjustesApi.instancia.proveedor;
      if (!cfg.valido) {
        setState(() =>
            _estado = t('generar.api_falta', {'falta': _queFaltaApi(cfg)}));
        return;
      }
      proveedor = ProveedorOpenAI(cfg);
    }
    final gen = GeneradorHistorias(proveedor: proveedor);
    final premisas = _lineas(_premisas.text);
    final pers = _lineas(_personajes.text);
    final lugs = _lineas(_lugares.text);
    final modo = usarApi
        ? t('generar.modo_crear_con_modelo', {
            'perfil': AjustesApi.instancia.perfilParaUsar.nombre,
            'modelo': AjustesApi.instancia.perfilParaUsar.modelo,
          })
        : t('generar.modo_crear_sin_api');
    setState(() {
      _corriendo = true;
      _estado =
          t('generar.generando_filas_modo', {'n': _cantidad, 'modo': modo});
    });
    try {
      final filas = _parseoJson
          ? await _filasDesdeFlujo(proveedor, usarApi: usarApi)
          : usarApi
              ? await gen.conModelo(
                  cantidad: _cantidad,
                  listaPremisas: premisas,
                  listaPersonajes: pers,
                  listaLugares: lugs,
                  plantillaInstruccion: _instruccion.text.trim(),
                  plantillaEntrada: _entrada.text.trim(),
                  progreso: (h, total) {
                    if (mounted) {
                      setState(() => _estado = t(
                          'generar.generando_progreso_modo',
                          {'actual': h, 'total': total, 'modo': modo}));
                    }
                  })
              : gen.porPlantilla(
                  max: _cantidad,
                  listaPremisas: premisas,
                  listaPersonajes: pers,
                  listaLugares: lugs,
                  plantillaInstruccion: _instruccion.text.trim(),
                  plantillaEntrada: _entrada.text.trim(),
                  plantillaSalida: _salida.text.trim(),
                );
      if (mounted) {
        setState(() {
          _generadas = [..._generadas, ...filas];
          _ultimoModo = modo;
          _registrar(filas.length, modo);
          _estado = t('generar.agregadas_filas', {
            'n': filas.length,
            'modo': modo,
            'total': _generadas.length,
          });
        });
        _tabs.animateTo(3);
      }
    } catch (e) {
      if (mounted) setState(() => _estado = t('generar.error', {'error': e}));
    } finally {
      proveedor?.cerrar();
      if (mounted) setState(() => _corriendo = false);
    }
  }

  /// Explicit save: the user picks the destination. On Android the picker
  /// gives a SAF destination and we hand it the bytes; on desktop it
  /// returns the path and the repository writes it.
  Future<void> _guardarComo() async {
    if (_generadas.isEmpty || _corriendo) return;
    final filas = _generadas;
    String? ruta;
    if (Platform.isAndroid) {
      ruta = await FilePicker.platform.saveFile(
        dialogTitle: t('generar.guardar_jsonl_como'),
        fileName: 'generado.jsonl',
        bytes: Uint8List.fromList(utf8.encode(RepositorioDataset.textoJsonl(
            filas,
            origin: 'generation',
            generator: _usarModelo ? 'model' : 'template'))),
      );
    } else {
      ruta = await FilePicker.platform.saveFile(
        dialogTitle: t('generar.guardar_jsonl_como'),
        fileName: 'generado.jsonl',
      );
      if (ruta != null) {
        await RepositorioDataset.escribir(ruta, filas,
            origin: 'generation',
            generator: _usarModelo ? 'model' : 'template');
      }
    }
    if (!mounted) return;
    setState(() => _estado = ruta == null
        ? t('generar.guardado_cancelado')
        : Platform.isAndroid
            ? t('generar.guardado_filas', {'n': filas.length})
            : t('generar.guardado_filas_ruta',
                {'n': filas.length, 'ruta': ruta}));
  }

  /// The chat conversation as a row: `{"messages": [...]}`.
  FilaDataset _filaChat() {
    final mensajes = [
      for (final b in _chat)
        if (b.texto.text.trim().isNotEmpty)
          {'role': b.role, 'content': b.texto.text},
    ];
    return FilaDataset(
      instruccion: '',
      salida: '',
      extra: {'messages': mensajes},
    );
  }

  /// Chat save to disk: always asks for the destination. Each
  /// conversation is a JSONL line in the `messages` format.
  Future<void> _guardarChat() async {
    final fila = _filaChat();
    if (fila.messages.isEmpty) {
      setState(() => _estado = t('generar.chat_vacio'));
      return;
    }
    final texto = RepositorioDataset.textoJsonl([fila],
        origin: 'chat', generator: 'chat sintético');
    setState(() => _guardandoChat = true);
    String? ruta;
    try {
      if (Platform.isAndroid) {
        ruta = await FilePicker.platform.saveFile(
          dialogTitle: t('generar.guardar_chat_jsonl_como'),
          fileName: 'chat_sintetico.jsonl',
          bytes: Uint8List.fromList(utf8.encode(texto)),
        );
      } else {
        ruta = await FilePicker.platform.saveFile(
          dialogTitle: t('generar.guardar_chat_jsonl_como'),
          fileName: 'chat_sintetico.jsonl',
        );
        if (ruta != null) {
          await RepositorioDataset.escribir(ruta, [fila],
              origin: 'chat', generator: 'chat sintético');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _guardandoChat = false;
          _estado = t('generar.error_guardando', {'error': e});
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _guardandoChat = false;
      _estado = ruta == null
          ? t('generar.guardado_cancelado')
          : Platform.isAndroid
              ? t('generar.chat_guardado')
              : t('generar.chat_guardado_ruta', {'ruta': ruta});
    });
  }

  /// Abre un JSONL de conversaciones y carga la primera fila de chat en
  /// los bloques, para editarla o reguardarla con el formato que tenga.
  Future<void> _abrirChat() async {
    final ruta = await elegirJsonl();
    if (ruta == null) return;
    List<FilaDataset> filas;
    try {
      filas = await RepositorioDataset.leer(ruta);
    } catch (e) {
      if (mounted)
        setState(() => _estado = t('generar.error_abriendo', {'error': e}));
      return;
    }
    FilaDataset? fila;
    for (final f in filas) {
      if (f.isChat) {
        fila = f;
        break;
      }
    }
    if (fila == null) {
      if (!mounted) return;
      setState(
          () => _estado = t('generar.archivo_sin_chat', {'n': filas.length}));
      return;
    }
    for (final b in _chat) {
      b.dispose();
    }
    _chat.clear();
    final filaChat = fila;
    for (final m in filaChat.messages) {
      _chat.add(
          _BloqueDialogo('${m['role'] ?? 'user'}', '${m['content'] ?? ''}'));
    }
    if (mounted) {
      final meta = RepositorioDataset.ultimosMetadatos;
      setState(() => _estado = meta == null
          ? t('generar.chat_cargado', {
              'archivo': nombreBase(ruta),
              'n': filaChat.messages.length,
            })
          : t('generar.chat_cargado_meta', {
              'archivo': nombreBase(ruta),
              'n': filaChat.messages.length,
              'meta': meta.descripcion,
            }));
    }
  }

  /// Reglas simples que no cumplió [texto]:
  /// - `contiene: algo` (debe aparecer, sin distinguir mayúsculas)
  /// - `no contiene: algo`
  /// - `empieza: algo`
  /// - `termina: algo`
  /// - `min: N` / `max: N` (largo en caracteres)
  /// - `regex: patrón`
  /// Una regla sin prefijo conocido se trata como `contiene`.
  static List<String> _comprobarReglas(String texto, List<String> reglas) {
    final t = texto.toLowerCase();
    final falladas = <String>[];
    for (final regla in reglas) {
      final r = regla.trim();
      if (r.isEmpty) continue;
      final i = r.indexOf(':');
      final prefijo = (i < 0 ? '' : r.substring(0, i)).trim().toLowerCase();
      final valor = i < 0 ? r : r.substring(i + 1).trim();
      final v = valor.toLowerCase();
      bool ok;
      switch (prefijo) {
        case 'no contiene':
          ok = !t.contains(v);
        case 'empieza':
          ok = t.startsWith(v);
        case 'termina':
          ok = t.endsWith(v);
        case 'min':
          ok = texto.length >= (int.tryParse(valor) ?? 0);
        case 'max':
          ok = texto.length <= (int.tryParse(valor) ?? 0);
        case 'regex':
          try {
            ok = RegExp(valor, caseSensitive: false).hasMatch(texto);
          } catch (_) {
            ok = false;
          }
        case 'contiene':
          ok = t.contains(v);
        default:
          ok = t.contains(r.toLowerCase());
      }
      if (!ok) falladas.add(r);
    }
    return falladas;
  }

  /// Resumen siempre visible de qué va a generar «Generar ahora»:
  /// cuántas filas, con qué modelo (o plantillas) y desde qué pestaña.
  String _resumenGeneracion() {
    final origen = _nombres[_tabs.index];
    if (!_usarModelo) {
      return t('generar.resumen_sin_api', {'n': _cantidad, 'origen': origen});
    }
    final p = AjustesApi.instancia.perfilParaUsar;
    if (!p.valido) {
      return t('generar.resumen_falta_api', {'n': _cantidad, 'origen': origen});
    }
    return t('generar.resumen_con_modelo', {
      'n': _cantidad,
      'perfil': p.nombre,
      'modelo': p.modelo,
      'origen': origen,
    });
  }

  /// «Generar ahora» genera según la pestaña activa: Chat usa los
  /// bloques; Crear (y Ejemplos/Vista previa) usa listas/plantillas
  /// o API según el switch.
  void _generarSegunPestana() {
    if (_tabs.index == 1) {
      _generarConIa();
    } else {
      _generar();
    }
  }

  /// Qué le falta a la config de API, para decirlo sin vueltas.
  String _queFaltaApi(ConfigProveedor cfg) {
    final faltan = [
      if (cfg.baseUrl.trim().isEmpty) t('generar.falta_endpoint'),
      if (cfg.modelo.trim().isEmpty) t('generar.falta_modelo'),
      if (cfg.apiKey.trim().isEmpty) t('generar.falta_api_key'),
    ];
    return faltan.join(', ');
  }

  /// Genera respuestas con el modelo a partir de los bloques: la
  /// orden va en system/user y el bloque assistant NO se manda como
  /// mensaje previo, es la plantilla/formato de respuesta esperada,
  /// así que viaja como instrucción de formato. La fila generada
  /// queda system+user+assistant con la respuesta real del modelo.
  /// Comprueba las reglas en cada una y agrega sólo las que cumplen
  /// (o todas si no hay reglas).
  Future<void> _generarConIa() async {
    final mensajes = [
      for (final b in _chat)
        if (b.texto.text.trim().isNotEmpty)
          {'role': b.role, 'content': b.texto.text},
    ];
    final pedido = [
      for (final m in mensajes)
        if (m['role'] != 'assistant') m,
    ];
    final formato = [
      for (final m in mensajes)
        if (m['role'] == 'assistant') '${m['content']}',
    ].join('\n');
    final cfg = AjustesApi.instancia.proveedor;
    if (!_usarModelo) {
      // Switch global (Crear) apagado: plantillas, aunque haya API.
      _generarChatPlantillas();
      return;
    }
    if (!cfg.valido) {
      // Switch API activo: nunca caer en silencio a plantillas.
      setState(() => _estado =
          t('generar.api_falta_en_crear', {'falta': _queFaltaApi(cfg)}));
      return;
    }
    if (!pedido.any((m) => m['role'] == 'user')) {
      setState(() => _estado = t('generar.indicacion_sin_user'));
      return;
    }
    final reglas = _lineas(_reglas.text);
    final propio = _promptPropio.text.trim();
    // Variables por fila, rotando las listas de Crear igual que
    // plantillas: nunca mandar {premisa} crudo a la API.
    final premisas = _lineas(_premisas.text);
    final pers = _lineas(_personajes.text);
    final lugs = _lineas(_lugares.text);
    Map<String, Object?> varsPara(int i) => {
          'premisa': premisas.isEmpty ? '' : premisas[i % premisas.length],
          'personaje': pers.isEmpty ? '' : pers[i % pers.length],
          'lugar': lugs.isEmpty ? '' : lugs[i % lugs.length],
          'i': i,
          'largas': 150,
        };
    final proveedor = ProveedorOpenAI(cfg);
    setState(() {
      _enviando = true;
      _estado = t('generar.generando_cantidad_modelo',
          {'n': _cantidad, 'modelo': cfg.modelo});
    });
    var validas = 0;
    var invalidas = 0;
    try {
      for (var i = 0; i < _cantidad; i++) {
        if (!mounted) break;
        setState(() => _estado = t('generar.generando_progreso_modelo', {
              'actual': i + 1,
              'total': _cantidad,
              'modelo': cfg.modelo,
              'validas': validas,
              'descartadas': invalidas,
            }));
        final vars = varsPara(i);
        final pedidoFila = [
          for (final m in pedido)
            {
              'role': m['role'],
              'content': ParseoFlujo.expandir('${m['content']}', vars),
            },
        ];
        final paraEnviar = [
          if (propio.isNotEmpty)
            {
              'role': 'system',
              'content': ParseoFlujo.expandir(propio, vars),
            },
          ...pedidoFila,
          if (formato.isNotEmpty)
            {
              'role': 'user',
              'content': 'Formato de respuesta esperado: '
                  '${ParseoFlujo.expandir(formato, vars)}',
            },
          if (reglas.isNotEmpty)
            {
              'role': 'user',
              'content': 'Cumplí estas reglas en tu respuesta:\n'
                  '${reglas.map((r) => '- $r').join('\n')}',
            },
        ];
        final texto = await proveedor.conversar(paraEnviar);
        final falladas = _comprobarReglas(texto, reglas);
        if (falladas.isEmpty) {
          validas++;
          _generadas = [
            ..._generadas,
            FilaDataset(
              instruccion: '',
              salida: '',
              extra: {
                'messages': [
                  ...pedidoFila,
                  {'role': 'assistant', 'content': texto},
                ],
              },
            ),
          ];
        } else {
          invalidas++;
        }
      }
      if (mounted) {
        setState(() {
          _ultimoModo = t('generar.modo_chat_con_modelo', {
            'perfil': AjustesApi.instancia.perfilParaUsar.nombre,
            'modelo': cfg.modelo,
          });
          _registrar(validas, _ultimoModo, descartadas: invalidas);
          _estado = invalidas > 0
              ? t('generar.agregadas_chat_descartadas', {
                  'n': validas,
                  'modo': _ultimoModo,
                  'total': _generadas.length,
                  'descartadas': invalidas,
                })
              : t('generar.agregadas_filas', {
                  'n': validas,
                  'modo': _ultimoModo,
                  'total': _generadas.length,
                });
        });
        _tabs.animateTo(3);
      }
    } catch (e) {
      if (mounted)
        setState(() => _estado = t('generar.error_generando', {'error': e}));
    } finally {
      proveedor.cerrar();
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Botón «Modelo: actual» que abre la lista de endpoints.
  Widget _botonModelo() {
    final a = AjustesApi.instancia;
    final actual = a.perfilParaUsar;
    final etiqueta = actual.valido
        ? '${actual.nombre} · ${actual.modelo}'
        : t('generar.modelo_ninguno_valido');
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: _elegirModelo,
        icon: const Icon(Icons.dns_outlined, size: 18),
        label: Text(t('generar.modelo_etiqueta', {'etiqueta': etiqueta})),
      ),
    );
  }

  /// Ventana con todos los perfiles/endpoint cargados: tocar uno lo
  /// deja activo y guardado, sin ir a Ajustes.
  Future<void> _elegirModelo() async {
    final a = AjustesApi.instancia;
    // perfilParaUsar deja activo el válido si el activo no lo era.
    final activoId = a.perfilParaUsar.id;
    final hayValido = a.perfiles.any((p) => p.valido);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('generar.elegir_endpoint_modelo')),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!hayValido)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(t('generar.ningun_endpoint_completo')),
              ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final p in a.perfiles)
                  ListTile(
                    leading: Icon(
                      p.valido
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_outlined,
                      color: p.valido ? Colors.green : Colors.orange,
                    ),
                    title: Text(p.modelo.trim().isEmpty
                        ? t('generar.sin_modelo', {'nombre': p.nombre})
                        : '${p.nombre} · ${p.modelo}'),
                    subtitle: Text(
                        '${Uri.tryParse(p.baseUrl)?.host ?? p.baseUrl} · '
                        '${p.valido ? t('generar.listo_con_api_key') : t('generar.le_falta', {
                                'falta': _queFaltaApi(ConfigProveedor(
                                    baseUrl: p.baseUrl,
                                    apiKey: p.apiKeyActiva,
                                    modelo: p.modelo))
                              })}'),
                    trailing: p.id == activoId
                        ? const Icon(Icons.radio_button_checked)
                        : const Icon(Icons.radio_button_unchecked),
                    onTap: () async {
                      final mensajero = ScaffoldMessenger.of(context);
                      a.perfilActivoId = p.id;
                      try {
                        await a.guardar();
                      } catch (_) {}
                      if (mounted) {
                        setState(() => _estado = t('generar.modelo_activo',
                            {'nombre': p.nombre, 'modelo': p.modelo}));
                        mensajero.showSnackBar(
                          SnackBar(
                              content: Text(t('generar.modelo_activo',
                                  {'nombre': p.nombre, 'modelo': p.modelo}))),
                        );
                      }
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
              ]),
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onIrAAjustes?.call();
            },
            child: Text(t('generar.ir_a_ajustes')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t('comun.cancelar')),
          ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _tabChat() {
    final bloqueado = _guardandoChat || _enviando;
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 900) {
        Widget panel(List<Widget> hijos) => Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant),
              ),
              child:
                  ListView(padding: const EdgeInsets.all(16), children: hijos),
            );
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: panel(_chatColumnaBloques(bloqueado))),
          Expanded(child: panel(_chatColumnaJson(bloqueado))),
        ]);
      }
      return ListView(padding: const EdgeInsets.all(16), children: [
        ..._chatColumnaBloques(bloqueado),
        const Divider(height: 32),
        ..._chatColumnaJson(bloqueado),
      ]);
    });
  }

  List<Widget> _chatColumnaBloques(bool bloqueado) => [
        Row(children: [
          Flexible(
            child: Text(t('generar.cadena_dialogo'),
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: t('generar.cadena_dialogo_tooltip'),
            child: Icon(Icons.info_outline_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ]),
        const SizedBox(height: 6),
        Text(t('generar.cadena_dialogo_descripcion'),
            style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
        for (var i = 0; i < _chat.length; i++) _chatBloqueCard(i, bloqueado),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: bloqueado
              ? null
              : () => setState(() => _chat.add(_BloqueDialogo('user', ''))),
          child: CustomPaint(
            painter:
                _BordePunteado(Theme.of(context).colorScheme.outlineVariant),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add_rounded,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 6),
                Text(t('generar.agregar_bloque'),
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(t('generar.soporta_roles'),
              style: const TextStyle(fontSize: 11)),
        ),
        const Divider(height: 24),
        ExpansionTile(
          title: Text(t('generar.modelo_e_instrucciones')),
          tilePadding: EdgeInsets.zero,
          children: _chatControles(bloqueado),
        ),
      ];

  Widget _chatBloqueCard(int i, bool bloqueado) {
    final b = _chat[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            // Chip de rol de color + selector con borde, como la guía.
            Chip(
              label: Text(b.role,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              backgroundColor: switch (b.role) {
                'system' => const Color(0xFF7C5CFC),
                'user' => const Color(0xFF2E9E5B),
                'assistant' => const Color(0xFF14919B),
                _ => const Color(0xFF8A6D3B),
              },
              side: BorderSide.none,
              visualDensity: VisualDensity.compact,
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              tooltip: t('generar.rol'),
              enabled: !bloqueado,
              onSelected: (v) => setState(() => b.role = v),
              itemBuilder: (_) => [
                for (final r in ['system', 'user', 'assistant', 'tool'])
                  PopupMenuItem(value: r, child: Text(r)),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(b.role,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(t('generar.bloque_n', {'n': i + 1}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
            _botonBloque(
              tooltip: t('generar.subir'),
              icon: Icons.arrow_upward_rounded,
              onPressed: bloqueado || i == 0 ? null : () => _moverBloque(i, -1),
            ),
            _botonBloque(
              tooltip: t('generar.bajar'),
              icon: Icons.arrow_downward_rounded,
              onPressed: bloqueado || i == _chat.length - 1
                  ? null
                  : () => _moverBloque(i, 1),
            ),
            _botonBloque(
              tooltip: t('generar.duplicar'),
              icon: Icons.copy_rounded,
              color: const Color(0xFFE57373),
              onPressed: bloqueado ? null : () => _duplicarBloque(i),
            ),
            _botonBloque(
              tooltip: t('comun.quitar'),
              icon: Icons.delete_outline_rounded,
              color: const Color(0xFFE57373),
              onPressed: bloqueado || _chat.length <= 1
                  ? null
                  : () {
                      final b = _chat.removeAt(i);
                      b.dispose();
                      setState(() {});
                    },
            ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: b.texto,
            enabled: !bloqueado,
            onChanged: (_) => setState(() {}),
            minLines: 1,
            maxLines: 6,
            decoration: InputDecoration(
                labelText: t('generar.contenido_variables'),
                border: const OutlineInputBorder(),
                isDense: true),
          ),
          const SizedBox(height: 2),
          Row(children: [
            // "+N variable detectada: {x}" como la guía; sin variables,
            // nada (honesto).
            Builder(builder: (context) {
              final vars = RegExp(r'\{[a-zA-Z_]+\}')
                  .allMatches(b.texto.text)
                  .map((m) => m.group(0)!)
                  .toSet()
                  .toList();
              if (vars.isEmpty) return const SizedBox.shrink();
              return Chip(
                label: Text(
                    t(
                        vars.length > 1
                            ? 'generar.variables_detectadas'
                            : 'generar.variable_detectada',
                        {'n': vars.length, 'variables': vars.join(' ')}),
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF9DB8FF))),
                backgroundColor: const Color(0xFF1D2A4D),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              );
            }),
            const Spacer(),
            TextButton.icon(
              onPressed: bloqueado ? null : () => _agregarVariable(b),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text(t('generar.agregar_variable')),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ]),
        ]),
      ),
    );
  }

  /// Botón de acción del bloque: icono en caja con borde, como la guía.
  Widget _botonBloque({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    Color? color,
  }) =>
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(icon, size: 16),
          color: color,
          onPressed: onPressed,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            side:
                BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      );

  /// Inserta `{variable}` en el cursor del bloque (o al final).
  void _agregarVariable(_BloqueDialogo b) {
    const marca = '{variable}';
    final sel = b.texto.selection;
    final texto = b.texto.text;
    final pos = sel.isValid ? sel.start : texto.length;
    final fin = sel.isValid ? sel.end : texto.length;
    b.texto.value = TextEditingValue(
      text: texto.replaceRange(pos, fin, marca),
      selection: TextSelection(
          baseOffset: pos + 1, extentOffset: pos + marca.length - 1),
    );
    setState(() {});
  }

  List<Widget> _chatControles(bool bloqueado) {
    return [
      Text(t(
          'generar.cantidad_api_en_crear', {'resumen': _resumenGeneracion()})),
      const SizedBox(height: 8),
      _campo(t('generar.instrucciones_propias'), _promptPropio,
          minLineas: 2, maxLineas: null),
      _campo(t('generar.reglas_respuesta'), _reglas,
          minLineas: 2, maxLineas: null, ayuda: t('generar.reglas_ayuda')),
      if (_enviando) ...[
        const SizedBox(height: 8),
        const LinearProgressIndicator(),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: bloqueado ? null : _generarConIa,
          icon: const Icon(Icons.auto_awesome_rounded),
          label: Text(
              _enviando ? t('generar.generando') : t('generar.generar_ahora')),
        ),
        OutlinedButton.icon(
          onPressed: bloqueado ? null : _guardarChat,
          icon: const Icon(Icons.save_alt_rounded),
          label: Text(t('comun.guardar_con_puntos')),
        ),
        OutlinedButton.icon(
          onPressed: bloqueado ? null : _abrirChat,
          icon: const Icon(Icons.folder_open_rounded),
          label: Text(t('comun.abrir_con_puntos')),
        ),
      ]),
    ];
  }

  List<Widget> _chatColumnaJson(bool bloqueado) {
    final texto = _chatJsonTexto();
    final valido = _jsonValido(texto);
    final tokens = (texto.length / 4).round();
    final mensajes = _chat.where((b) => b.texto.text.trim().isNotEmpty).length;
    const verde = Color(0xFF7EE2A0);
    Widget columna(String etiqueta, String valor, {Color? color}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etiqueta,
                style: TextStyle(
                    fontSize: 12,
                    color: color ??
                        Theme.of(context).colorScheme.onSurfaceVariant)),
            Text(valor,
                style: TextStyle(fontWeight: FontWeight.w600, color: color)),
          ],
        );
    return [
      Row(children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(t('generar.json_encadenado_resultante'),
                maxLines: 1,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ),
        ),
        Chip(
          avatar: Icon(
              valido ? Icons.check_circle_rounded : Icons.error_rounded,
              size: 16,
              color: valido ? verde : Colors.red),
          label: Text(
              valido ? t('generar.json_valido') : t('generar.json_invalido'),
              style: TextStyle(color: valido ? verde : Colors.red)),
          backgroundColor: Colors.transparent,
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 4),
        Chip(
          label: Text(t('generar.en_vivo'),
              style: const TextStyle(color: Colors.white, fontSize: 12)),
          backgroundColor: const Color(0xFF2E7D4F),
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        ),
      ]),
      const SizedBox(height: 8),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border:
              Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: SelectableText.rich(_jsonResaltado(texto),
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
      ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: IntrinsicHeight(
            child: Row(children: [
              Expanded(
                  child: columna(
                      t('generar.validacion'),
                      valido
                          ? t('generar.validacion_correcta')
                          : t('generar.validacion_con_errores'),
                      color: valido ? verde : Colors.red)),
              const VerticalDivider(width: 24),
              Expanded(
                  child: columna(
                      t('generar.mensajes'),
                      t('generar.mensajes_tokens',
                          {'n': mensajes, 'tokens': tokens}))),
              const VerticalDivider(width: 24),
              Expanded(
                  child: columna(
                      t('generar.formato'), t('generar.formato_json_utf8'))),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _copiarJson(texto),
            icon: const Icon(Icons.copy_rounded),
            label: Text(t('generar.copiar_json')),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            onPressed: bloqueado ? null : _descargarChatJson,
            icon: const Icon(Icons.download_rounded),
            label: Text(t('generar.descargar_json')),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: Text(
              _vistaVariables
                  ? t('generar.vista_variables_nota')
                  : t('generar.sin_guardar_nota'),
              style: const TextStyle(fontSize: 12)),
        ),
        Text(t('generar.vista_previa_variables'),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        Switch(
          value: _vistaVariables,
          onChanged: (v) => setState(() => _vistaVariables = v),
        ),
      ]),
    ];
  }

  /// JSON con resaltado: claves en violeta/verde, valores en celeste.
  TextSpan _jsonResaltado(String texto) {
    final spans = <TextSpan>[];
    final re = RegExp(r'"(role|content|messages)"(\s*:)?|"(?:[^"\\]|\\.)*"');
    var i = 0;
    for (final m in re.allMatches(texto)) {
      if (m.start > i) spans.add(TextSpan(text: texto.substring(i, m.start)));
      final clave = m.group(1);
      spans.add(TextSpan(
        text: m.group(0),
        style: TextStyle(
            color: clave == 'content'
                ? const Color(0xFF7EE2A0)
                : clave != null
                    ? const Color(0xFFB79CFF)
                    : const Color(0xFF9CDCFE)),
      ));
      i = m.end;
    }
    if (i < texto.length) spans.add(TextSpan(text: texto.substring(i)));
    return TextSpan(children: spans);
  }

  String _chatJsonTexto() {
    String contenido(String texto) {
      if (!_vistaVariables) return texto;
      // Primera línea de cada lista de Crear; si está vacía, la
      // variable queda como está (no se inventa un valor).
      String primera(TextEditingController c) {
        final lineas = _lineas(c.text);
        return lineas.isEmpty ? '' : lineas.first;
      }

      var r = texto;
      for (final (marca, valor) in [
        ('{premisa}', primera(_premisas)),
        ('{personaje}', primera(_personajes)),
        ('{lugar}', primera(_lugares)),
      ]) {
        if (valor.isNotEmpty) r = r.replaceAll(marca, valor);
      }
      return r;
    }

    return const JsonEncoder.withIndent('  ').convert({
      'messages': [
        for (final b in _chat)
          if (b.texto.text.trim().isNotEmpty)
            {'role': b.role, 'content': contenido(b.texto.text)},
      ],
    });
  }

  bool _jsonValido(String texto) {
    try {
      jsonDecode(texto);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _copiarJson(String texto) async {
    await Clipboard.setData(ClipboardData(text: texto));
    if (mounted) setState(() => _estado = t('generar.json_copiado'));
  }

  Future<void> _descargarChatJson() async {
    final fila = _filaChat();
    if (fila.messages.isEmpty) {
      setState(() => _estado = t('generar.chat_vacio'));
      return;
    }
    final texto = const JsonEncoder.withIndent('  ').convert(fila.toJson());
    String? ruta;
    if (Platform.isAndroid) {
      ruta = await FilePicker.platform.saveFile(
        dialogTitle: t('generar.guardar_json_como'),
        fileName: 'chat.json',
        bytes: Uint8List.fromList(utf8.encode(texto)),
      );
    } else {
      ruta = await FilePicker.platform.saveFile(
        dialogTitle: t('generar.guardar_json_como'),
        fileName: 'chat.json',
      );
      if (ruta != null) await File(ruta).writeAsString(texto);
    }
    if (!mounted) return;
    setState(() => _estado = ruta == null
        ? t('generar.guardado_cancelado')
        : Platform.isAndroid
            ? t('generar.json_guardado')
            : t('generar.json_guardado_ruta', {'ruta': ruta}));
  }

  void _moverBloque(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _chat.length) return;
    setState(() {
      final b = _chat.removeAt(i);
      _chat.insert(j, b);
    });
  }

  void _duplicarBloque(int i) {
    final b = _chat[i];
    setState(() => _chat.insert(i + 1, _BloqueDialogo(b.role, b.texto.text)));
  }

  /// Without API: expands the block templates with the lists
  /// (premisa/personaje/lugar) to build conversations locally.
  void _generarChatPlantillas() {
    final premisas = _lineas(_premisas.text);
    final pers = _lineas(_personajes.text);
    final lugs = _lineas(_lugares.text);
    final ps = premisas.isEmpty ? <String?>[null] : premisas;
    final pe = pers.isEmpty ? <String?>[null] : pers;
    final lu = lugs.isEmpty ? <String?>[null] : lugs;
    final combos = <({String? premisa, String? personaje, String? lugar})>[];
    for (final l in lu) {
      for (final p in pe) {
        for (final s in ps) {
          combos.add((premisa: s, personaje: p, lugar: l));
        }
      }
    }
    final out = <FilaDataset>[];
    for (var i = 0; i < combos.length && i < _cantidad; i++) {
      final c = combos[i];
      final vars = <String, Object?>{
        'premisa': c.premisa ?? '',
        'personaje': c.personaje ?? '',
        'lugar': c.lugar ?? '',
        'i': i,
        'largas': 150,
      };
      final mensajes = [
        for (final b in _chat)
          if (b.texto.text.trim().isNotEmpty)
            {
              'role': b.role,
              'content': ParseoFlujo.expandir(b.texto.text, vars),
            },
      ];
      out.add(FilaDataset(
          instruccion: '', salida: '', extra: {'messages': mensajes}));
    }
    setState(() {
      _generadas = [..._generadas, ...out];
      _ultimoModo = t('generar.modo_chat_sin_api');
      _registrar(out.length, _ultimoModo);
      _estado = t('generar.agregadas_filas', {
        'n': out.length,
        'modo': _ultimoModo,
        'total': _generadas.length,
      });
    });
    _tabs.animateTo(3);
  }

  Widget _campo(String etiqueta, TextEditingController c,
      {int? minLineas, int? maxLineas, String? ayuda, bool mono = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: ayuda == null ? 8 : 20),
      child: TextField(
        controller: c,
        enabled: !_corriendo,
        style: mono
            ? const TextStyle(fontFamily: 'monospace', fontSize: 12)
            : null,
        minLines: minLineas,
        maxLines: maxLineas,
        decoration: InputDecoration(
          labelText: etiqueta,
          alignLabelWithHint: true,
          helperText: ayuda,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  /// Pedido exacto que se enviará al modelo en la primera fila,
  /// derivado de instrucción+entrada ya expandidos: lo que ves es
  /// lo que se manda, y la fila guarda esa misma instrucción.
  Widget _vistaPedido() {
    final cs = Theme.of(context).colorScheme;
    String primera(TextEditingController c, List<String> defecto) {
      final l = _lineas(c.text);
      return l.isEmpty ? defecto.first : l.first;
    }

    String x(String tpl) => expandirPlantilla(tpl,
        premisa: primera(_premisas, premisasEjemplo),
        personaje: primera(_personajes, personajesEjemplo),
        lugar: primera(_lugares, lugaresEjemplo));
    final pedido = pedidoAlModelo(
        instruccion: x(_instruccion.text), entrada: x(_entrada.text));
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            _usarModelo
                ? t('generar.pedido_exacto_api')
                : t('generar.pedido_exacto_sin_api'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(t('generar.pedido_descripcion'),
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        SelectableText(pedido,
            style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace')),
      ]),
    );
  }

  Widget _tabCrear() {
    final cs = Theme.of(context).colorScheme;
    // Mismo lenguaje visual que Chat/Ejemplos (referencia_uno): panel
    // redondeado con borde y título grande; controles y lógica intactos.
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Flexible(
            child: Text(t('generar.crear_titulo'),
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: t('generar.crear_tooltip'),
            child: Icon(Icons.info_outline_rounded,
                size: 18, color: cs.onSurfaceVariant),
          ),
        ]),
        const SizedBox(height: 6),
        Text(t('generar.crear_subtitulo'),
            style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 14),
        Row(children: [
          Text(t('generar.cantidad'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF2F6BFF),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(t('generar.filas_n', {'n': _cantidad}),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ),
        ]),
        Slider(
          value: _cantidad.toDouble(),
          min: 1,
          max: 500,
          divisions: 499,
          activeColor: const Color(0xFF2F6BFF),
          onChanged:
              _corriendo ? null : (v) => setState(() => _cantidad = v.round()),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _usarModelo,
          onChanged: _corriendo ? null : (v) => setState(() => _usarModelo = v),
          title: Text(t('generar.usar_modelo')),
          subtitle: Text(t('generar.usar_modelo_descripcion')),
        ),
        _botonModelo(),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _parseoJson,
          onChanged: _corriendo ? null : (v) => setState(() => _parseoJson = v),
          title: Text(t('generar.parseo_json_titulo')),
          subtitle: Text(t('generar.parseo_json_descripcion')),
        ),
        if (_parseoJson) ...[
          const Divider(height: 24),
          Text(t('generar.entrada_flujo_titulo'),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _campo(t('generar.entrada_variables'), _entradaJson,
              minLineas: 5,
              maxLineas: null,
              mono: true,
              ayuda: t('generar.entrada_variables_ayuda')),
          _campo(t('generar.flujo_campo'), _flujoJson,
              minLineas: 6,
              maxLineas: null,
              mono: true,
              ayuda: t('generar.flujo_ayuda')),
          const Divider(height: 24),
          Text(t('generar.cadena_dialogo'),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(t('generar.cadena_crear_descripcion'),
              style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          for (var i = 0; i < _bloques.length; i++) ...[
            Row(children: [
              SizedBox(
                width: 110,
                child: DropdownButton<String>(
                  value: _bloques[i].role,
                  isExpanded: true,
                  items: [
                    for (final r in ['system', 'user', 'assistant'])
                      DropdownMenuItem(value: r, child: Text(r)),
                  ],
                  onChanged: _corriendo
                      ? null
                      : (v) {
                          if (v != null) setState(() => _bloques[i].role = v);
                        },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _bloques[i].texto,
                  enabled: !_corriendo,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: t('generar.contenido_variables_minuscula'),
                      border: const OutlineInputBorder(),
                      isDense: true),
                ),
              ),
              IconButton(
                tooltip: t('generar.quitar_bloque'),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                onPressed: _bloques.length <= 1
                    ? null
                    : () {
                        final b = _bloques.removeAt(i);
                        b.dispose();
                        setState(() {});
                      },
              ),
            ]),
            if (i < _bloques.length - 1)
              const Center(child: Icon(Icons.add, size: 16)),
          ],
          FilledButton.tonalIcon(
            onPressed: _corriendo
                ? null
                : () => setState(() =>
                    _bloques.add(_BloqueDialogo('assistant', '{salida}'))),
            icon: const Icon(Icons.add_rounded),
            label: Text(t('generar.agregar_bloque_mas')),
          ),
          const SizedBox(height: 8),
          Text(t('generar.json_encadenado_correcto'),
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(_cadenaTexto,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: _corriendo ? null : _usarCadenaComoFlujo,
            icon: const Icon(Icons.link_rounded),
            label: Text(t('generar.usar_cadena_como_flujo')),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _corriendo ? null : _generar,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(t('generar.generar_desde_flujo')),
          ),
          const SizedBox(height: 8),
        ],
        if (!_parseoJson) ...[
          const Divider(height: 24),
          Text(t('generar.tus_datos'),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _campo(t('generar.premisas'), _premisas,
              minLineas: 3,
              maxLineas: null,
              ayuda: t('generar.vacio_ejemplos')),
          _campo(t('generar.personajes'), _personajes,
              minLineas: 3,
              maxLineas: null,
              ayuda: t('generar.vacio_ejemplos')),
          _campo(t('generar.lugares'), _lugares,
              minLineas: 3,
              maxLineas: null,
              ayuda: t('generar.vacio_ejemplos')),
          const Divider(height: 24),
          Text(t('generar.tu_parseo'),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(t('generar.variables_lista'),
              style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          _campo(t('generar.instruccion_campo'), _instruccion, maxLineas: 3),
          _campo(t('generar.entrada_campo'), _entrada, maxLineas: 3),
          if (!_usarModelo)
            _campo(t('generar.salida_campo'), _salida, maxLineas: 4),
          _vistaPedido(),
        ],
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _corriendo ? null : _generar,
            icon: const Icon(Icons.auto_stories_rounded),
            label: Text(t('generar.generar_en_memoria')),
          ),
          OutlinedButton.icon(
            onPressed: (_corriendo || _generadas.isEmpty) ? null : _guardarComo,
            icon: const Icon(Icons.save_alt_rounded),
            label: Text(t('generar.guardar_en_disco')),
          ),
        ]),
      ]),
    );
  }

  Widget _tabEjemplos() {
    final cs = Theme.of(context).colorScheme;
    // Mismo lenguaje visual que Generar/Chat (referencia_uno): panel
    // redondeado con borde, título grande y tarjetas oscuras. No hay
    // guía propia de Ejemplos; los conteos son los reales de cada preset.
    (IconData, Color) aspecto(String id) => switch (id) {
          'cuentos' => (Icons.menu_book_rounded, const Color(0xFF7C5CFC)),
          'fabulas' => (Icons.pets_rounded, const Color(0xFF2E9E5B)),
          'noticias' => (Icons.newspaper_rounded, const Color(0xFF14919B)),
          _ => (Icons.quiz_rounded, const Color(0xFFB7791F)),
        };
    Widget tarjeta(EjemploGeneracion e) {
      final (icono, color) = aspecto(e.id);
      Widget conteo(String texto) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(texto, style: const TextStyle(fontSize: 11)),
          );
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icono, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(e.nombre,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(e.descripcion, style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              conteo(t('generar.conteo_premisas', {'n': e.premisas.length})),
              conteo(
                  t('generar.conteo_personajes', {'n': e.personajes.length})),
              conteo(t('generar.conteo_lugares', {'n': e.lugares.length})),
            ]),
            const SizedBox(height: 10),
            Text(
                t('generar.ejemplo_prefijo',
                    {'ejemplos': e.premisas.take(2).join(' · ')}),
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2F6BFF),
                    foregroundColor: Colors.white),
                onPressed: _corriendo ? null : () => _usarEjemplo(e),
                icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                label: Text(t('generar.usar_este_ejemplo')),
              ),
            ),
          ]),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final dosColumnas = c.maxWidth >= 760;
        final tarjetas = [for (final e in ejemplosGeneracion) tarjeta(e)];
        return ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Flexible(
              child: Text(t('generar.ejemplos_titulo'),
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: t('generar.ejemplos_tooltip'),
              child: Icon(Icons.info_outline_rounded,
                  size: 18, color: cs.onSurfaceVariant),
            ),
          ]),
          const SizedBox(height: 6),
          Text(t('generar.ejemplos_subtitulo'),
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 14),
          if (dosColumnas)
            for (var i = 0; i < tarjetas.length; i += 2) ...[
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: tarjetas[i]),
                const SizedBox(width: 12),
                Expanded(
                    child: i + 1 < tarjetas.length
                        ? tarjetas[i + 1]
                        : const SizedBox()),
              ]),
              const SizedBox(height: 12),
            ]
          else
            for (final t in tarjetas) ...[t, const SizedBox(height: 12)],
        ]);
      }),
    );
  }

  /// Quita la fila [i] de lo generado (antes de guardar).
  void _quitarGenerada(int i) {
    setState(() {
      _generadas = [..._generadas]..removeAt(i);
      if (_editando == i) {
        _editando = null;
      } else if (_editando != null && _editando! > i) {
        _editando = _editando! - 1;
      }
      _estado = t('generar.quitada_fila', {'n': _generadas.length});
    });
  }

  /// Abre/cierra el editor de una fila generada.
  void _editarGenerada(int i) {
    final f = _generadas[i];
    setState(() {
      if (_editando == i) {
        _editando = null;
        return;
      }
      _editando = i;
      _editorTexto.text = f.isChat ? f.messageFrom('assistant') : f.salida;
    });
  }

  /// Guarda lo editado en la fila [i].
  void _aplicarEdicion(int i) {
    final f = _generadas[i];
    final nuevo = _editorTexto.text;
    final FilaDataset editada;
    if (f.isChat) {
      final mensajes = [
        for (final m in f.messages) Map<String, Object?>.from(m),
      ];
      for (var j = mensajes.length - 1; j >= 0; j--) {
        if (mensajes[j]['role'] == 'assistant') {
          mensajes[j]['content'] = nuevo;
          break;
        }
      }
      editada = FilaDataset(
          instruccion: f.instruccion,
          entrada: f.entrada,
          salida: f.salida,
          idioma: f.idioma,
          extra: {...f.extra, 'messages': mensajes});
    } else {
      editada = FilaDataset(
          instruccion: f.instruccion,
          entrada: f.entrada,
          salida: nuevo,
          idioma: f.idioma,
          extra: f.extra);
    }
    setState(() {
      _generadas = [..._generadas]..[i] = editada;
      _editando = null;
      _estado = t('generar.fila_editada', {'n': i + 1});
    });
  }

  /// Registro visible de generación de la sesión.
  Widget _registroWidget() {
    if (_registroGeneracion.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t('generar.registro_titulo'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        for (final linea in _registroGeneracion)
          Text(linea, style: const TextStyle(fontSize: 13)),
      ]),
    );
  }

  Widget _tabVista() {
    final cs = Theme.of(context).colorScheme;
    // Mismo lenguaje visual que Crear/Ejemplos (referencia_uno): panel
    // redondeado con borde, título grande y conteo con pill azul. No hay
    // guía propia de Vista previa; el conteo es el real en memoria.
    Widget encabezado() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Text(t('generar.tab_vista_previa'),
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(width: 6),
              Tooltip(
                message: t('generar.vista_tooltip'),
                child: Icon(Icons.info_outline_rounded,
                    size: 18, color: cs.onSurfaceVariant),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF2F6BFF),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(t('generar.filas_n', {'n': _generadas.length}),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
                _ultimoModo.isEmpty
                    ? t('generar.vista_subtitulo')
                    : t('generar.vista_subtitulo_modo', {
                        'n': _generadas.length,
                        'modo': _ultimoModo,
                      }),
                style: const TextStyle(fontSize: 13)),
          ],
        );
    Widget panel(List<Widget> hijos) => Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: ListView(padding: const EdgeInsets.all(16), children: hijos),
        );
    if (_generadas.isEmpty) {
      return panel([
        encabezado(),
        _registroWidget(),
        const SizedBox(height: 48),
        Icon(Icons.visibility_outlined, size: 44, color: cs.onSurfaceVariant),
        const SizedBox(height: 12),
        Text(t('generar.todavia_nada'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(t('generar.usa_pestana_generar'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
      ]);
    }
    return panel([
      encabezado(),
      _registroWidget(),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2F6BFF),
              foregroundColor: Colors.white),
          onPressed: _guardarComo,
          icon: const Icon(Icons.save_alt_rounded),
          label: Text(t('generar.guardar_en_disco')),
        ),
        OutlinedButton.icon(
          onPressed: () => setState(() {
            _generadas = const [];
            _editando = null;
            _estado = t('generar.vista_vacia');
          }),
          icon: const Icon(Icons.clear_all_rounded),
          label: Text(t('generar.quitar_todas')),
        ),
      ]),
      const SizedBox(height: 12),
      for (var i = 0; i < _generadas.length; i++) ...[
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              dense: true,
              leading: _generadas[i].isChat
                  ? const Icon(Icons.chat_bubble_outline_rounded, size: 18)
                  : null,
              title: Text(
                  _generadas[i].isChat
                      ? t('generar.mensajes_roles', {
                          'n': _generadas[i].messages.length,
                          'roles': _generadas[i]
                              .messages
                              .map((m) => m['role'])
                              .join(' → '),
                        })
                      : _generadas[i].instruccion,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  _generadas[i].isChat
                      ? _generadas[i].messageFrom('assistant')
                      : _generadas[i].salida,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: t('comun.editar'),
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  onPressed: () => _editarGenerada(i),
                ),
                IconButton(
                  tooltip: t('comun.quitar'),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  onPressed: () => _quitarGenerada(i),
                ),
              ]),
            ),
            if (_editando == i)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(children: [
                  TextField(
                    controller: _editorTexto,
                    minLines: 3,
                    maxLines: 10,
                    decoration: InputDecoration(
                        labelText: _generadas[i].isChat
                            ? t('generar.respuesta_assistant')
                            : t('generar.salida_minuscula'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 4),
                  Row(children: [
                    FilledButton.tonalIcon(
                      onPressed: () => _aplicarEdicion(i),
                      icon: const Icon(Icons.check_rounded),
                      label: Text(t('comun.aplicar')),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => setState(() => _editando = null),
                      child: Text(t('comun.cancelar')),
                    ),
                  ]),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 10),
      ],
    ]);
  }

  List<String> get _nombres => [
        t('generar.tab_crear'),
        t('generar.tab_chat'),
        t('generar.tab_ejemplos'),
        t('generar.tab_vista_previa'),
      ];

  /// Barra superior de Generar (solo esta sección): LLMLab, pestañas
  /// Crear/Chat/Ejemplos/Vista previa y Exportar/Guardar/Generar ahora.
  Widget encabezado(BuildContext context) {
    final bloqueado = _guardandoChat || _enviando || _corriendo;
    final compacto = MediaQuery.sizeOf(context).width < 1120;
    return BarraSuperiorSeccion(
      seccion: t('generar.titulo_seccion'),
      pestanas: [
        for (var i = 0; i < _nombres.length; i++)
          (_nombres[i], _tabs.index == i, () => _tabs.animateTo(i)),
      ],
      acciones: [
        if (compacto)
          IconButton.outlined(
            tooltip: t('comun.exportar'),
            onPressed: bloqueado ? null : _descargarChatJson,
            icon: const Icon(Icons.download_rounded, size: 17),
          )
        else
          OutlinedButton.icon(
            onPressed: bloqueado ? null : _descargarChatJson,
            icon: const Icon(Icons.download_rounded, size: 17),
            label: Text(t('comun.exportar')),
          ),
        const SizedBox(width: 8),
        if (compacto)
          IconButton.outlined(
            tooltip: t('comun.guardar'),
            onPressed: bloqueado ? null : _guardarChat,
            icon: const Icon(Icons.save_rounded, size: 17),
          )
        else
          OutlinedButton.icon(
            onPressed: bloqueado ? null : _guardarChat,
            icon: const Icon(Icons.save_rounded, size: 17),
            label: Text(t('comun.guardar')),
          ),
        const SizedBox(width: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2F6BFF),
              foregroundColor: Colors.white),
          onPressed: bloqueado ? null : _generarSegunPestana,
          icon: const Icon(Icons.auto_awesome_rounded, size: 17),
          label: Text((_enviando || _corriendo)
              ? t('generar.generando')
              : t('generar.generar_ahora')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      if (!widget.encabezadoExterno)
        Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: encabezado(context)),
      SizedBox(
        height: 4,
        child:
            (_corriendo || _enviando) ? const LinearProgressIndicator() : null,
      ),
      Expanded(
        child: TabBarView(
          controller: _tabs,
          children: [_tabCrear(), _tabChat(), _tabEjemplos(), _tabVista()],
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: cs.outlineVariant)),
        ),
        child: Row(children: [
          Expanded(
              child: Text(_estado ?? t('generar.estado_inicial'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
          Text(_resumenGeneracion(),
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ]),
      ),
    ]);
  }
}

/// Borde punteado redondeado (el «+ Agregar bloque» de la guía);
/// Flutter no trae dashed border de fábrica.
class _BordePunteado extends CustomPainter {
  final Color color;
  const _BordePunteado(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final rrect =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    final path = Path()..addRRect(rrect);
    const guion = 6.0, hueco = 4.0;
    for (final metrica in path.computeMetrics()) {
      var d = 0.0;
      while (d < metrica.length) {
        canvas.drawPath(
            metrica.extractPath(d, (d + guion).clamp(0, metrica.length)),
            paint);
        d += guion + hueco;
      }
    }
  }

  @override
  bool shouldRepaint(_BordePunteado viejo) => viejo.color != color;
}
