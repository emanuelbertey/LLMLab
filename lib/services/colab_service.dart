import 'dart:async';

import 'package:flutter/foundation.dart';

import '../colab_cli/colab_auth.dart';
import '../colab_cli/colab_cuentas_sql.dart';
import '../colab_cli/colab_keep_alive.dart';
import '../colab_cli/colab_sessions.dart';
import 'nativo.dart';

/// Servicio Colab: singleton que vive toda la vida de la app y es la
/// ÚNICA fuente de estado Colab (autenticación, sesiones reales y ping).
/// La pestaña Colab y el diálogo cliente escuchan este notifier: lo que
/// pasa en uno se refleja en el otro sin reabrir nada.
///
/// Auth + keep-alive en Dart puro. El ping corre cada 60s contra el
/// endpoint activo (ver [ColabKeepAlive]); el detalle queda en [pingLog]
/// para el botón Log, la pestaña solo muestra el contador acumulado.
class ColabService extends ChangeNotifier {
  static final ColabService _instance = ColabService._();
  factory ColabService() => _instance;
  ColabService._();

  final ColabAuth auth = ColabAuth();

  /// Sesiones sobre el MISMO auth que usa el diálogo.
  late final ColabSessions sesionesApi = ColabSessions(auth);

  /// Ping Dart puro (doble modo + reporte).
  late final ColabKeepAlive pingDart = ColabKeepAlive(auth);

  /// Sesiones reales listadas de Colab (vacío = ninguna conocida).
  List<ColabSession> sesiones = [];

  /// Modo demo SOLO con --dev: sesión simulada sin cuenta, marcada
  /// «demo (--dev)» en toda la GUI. Nunca se activa en uso normal.
  bool demo = false;
  Timer? _demoTimer;

  static const endpointDemo = 'demo-cpu-std-1';

  /// true si hay tokens cargados (o demo --dev).
  bool get autenticado => demo || auth.isAuthenticated;

  /// Activa la demo --dev: autenticado demo, 1 sesión CPU Std
  /// corriendo y contador de pings avanzando cada 5s (simulado).
  void activarDemo() {
    if (demo) return;
    demo = true;
    sesiones = [
      ColabSession(endpoint: endpointDemo, variant: '0', machineShape: 0)
    ];
    activeEndpoint = endpointDemo;
    espejoInicio = DateTime.now();
    estadoConsultado = true;
    errorEstado = '';
    espejoError = '';
    espejoDart = 'demo (--dev): sin cuenta, ping simulado';
    void tick() {
      pingsTotales++;
      espejoPings++;
      pingDart.ultimoPing = DateTime.now();
      final t = pingDart.ultimoPing!;
      String dos(int n) => n.toString().padLeft(2, '0');
      pingDart.historial.add(
          '${dos(t.hour)}:${dos(t.minute)}:${dos(t.second)} '
          'nuestro=ok · cli=ok (demo)');
      while (pingDart.historial.length > 30) {
        pingDart.historial.removeAt(0);
      }
      espejoUltimoPing = pingDart.historial.last;
      notifyListeners();
    }

    tick();
    tick();
    tick();
    _demoTimer = Timer.periodic(const Duration(seconds: 5), (_) => tick());
    notifyListeners();
  }

  /// Consultando estado/sesiones ahora mismo.
  bool cargando = false;

  /// Ya se consultó Colab al menos una vez en esta corrida.
  bool estadoConsultado = false;

  /// Último error al consultar sesiones ("" = bien). Si hay error no se
  /// afirma «desconectado»: se conserva lo último conocido.
  String errorEstado = '';

  /// Cuándo se consultaron las sesiones por última vez.
  DateTime? ultimaConsulta;

  /// Duelo visible: ok/error por modo del ping Dart.
  String espejoDart = '';

  /// Historial del ping Dart (lo muestra el botón Log).
  List<String> get pingLog => pingDart.historial;

  bool _initialized = false;

  /// Cantidad de sesiones de Colab activas (para el panel de estado).
  int get activeSessionCount => sesiones.length;
  set activeSessionCount(int _) {
    // Compatibilidad: el conteo sale de [sesiones], no se fija a mano.
  }

  /// Endpoint que se mantiene en ping (null = nada).
  String? activeEndpoint;

  /// Cuándo empezó el ping del endpoint activo (para el contador).
  DateTime? espejoInicio;

  /// Pings OK de la sesión de ping actual.
  int espejoPings = 0;

  /// Pings OK acumulados en toda la corrida de la app (no se resetea
  /// al cambiar de sesión): es el contador que muestra la pestaña.
  int pingsTotales = 0;
  int _pingOkVisto = 0;

  /// Último error corto del ping ("" = bien).
  String espejoError = '';

  /// Endpoint que pineaba al cortarse (para desasignar la celda muerta).
  String espejoUltimoEndpoint = '';

  /// Log del último ping (código · latencia · hora).
  String espejoUltimoPing = '';

  /// true si hay algo en ping.
  bool get pingActivo => activeEndpoint != null && activeEndpoint!.isNotEmpty;

  /// Sesión en ping, si está entre las listadas.
  ColabSession? get sesionEnPing {
    for (final s in sesiones) {
      if (s.endpoint == activeEndpoint) return s;
    }
    return null;
  }

  /// Sesión principal a mostrar: la que pinea o la primera listada.
  ColabSession? get sesionPrincipal =>
      sesionEnPing ?? (sesiones.isNotEmpty ? sesiones.first : null);

  /// Hay sesión corriendo (listada o en ping), aunque la última
  /// consulta haya fallado.
  bool get haySesion => sesiones.isNotEmpty || pingActivo;

  Duration get espejoElapsed => espejoInicio != null
      ? DateTime.now().difference(espejoInicio!)
      : Duration.zero;

  /// Hora del último ping OK («14:05:33») o null si aún ninguno.
  String? get ultimoPingHora {
    final t = pingDart.ultimoPing;
    if (t == null) return null;
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(t.hour)}:${dos(t.minute)}:${dos(t.second)}';
  }

  // Autodetect desactivado: el ping es solo manual. Se deja el campo.
  bool autoDetect = false;

  /// Inicializar: carga tokens y consulta sesiones. Idempotente.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await refrescarEstado();
  }

  /// Consulta el estado real: tokens guardados y, si hay sesión de
  /// Google, la lista de runtimes. Nunca inventa: sin tokens queda
  /// «no autenticado», sin sesiones queda vacío, y si la consulta
  /// falla se conserva lo último conocido con [errorEstado] visible.
  Future<void> refrescarEstado() async {
    if (demo) {
      estadoConsultado = true;
      notifyListeners();
      return;
    }
    if (cargando) return;
    cargando = true;
    notifyListeners();
    try {
      try {
        await auth.loadTokens();
        await CuentasColab.restaurarLlaves();
        await auth.cargarGuardados();
      } catch (_) {}
      if (autenticado) {
        sesiones = await sesionesApi.list();
        errorEstado = '';
      } else if (!pingActivo) {
        sesiones = [];
        errorEstado = '';
      }
      ultimaConsulta = DateTime.now();
    } catch (e) {
      errorEstado = 'No se pudo consultar Colab: $e';
    } finally {
      estadoConsultado = true;
      cargando = false;
      await refrescarEspejo();
      notifyListeners();
    }
  }

  /// El diálogo lista/crea sesiones: se registran acá para que la
  /// pestaña las vea al instante.
  void registrarSesiones(List<ColabSession> lista) {
    sesiones = lista;
    estadoConsultado = true;
    ultimaConsulta = DateTime.now();
    errorEstado = '';
    notifyListeners();
  }

  /// Logout desde el diálogo: la pestaña deja de afirmar conexión.
  void registrarLogout() {
    if (demo) return;
    sesiones = [];
    errorEstado = '';
    estadoConsultado = true;
    notifyListeners();
  }

  /// Ping MANUAL: arranca el keep-alive Dart para [endpoint].
  Future<void> startKeepAlive(String endpoint) async {
    if (endpoint.isEmpty) return;
    if (demo) {
      activeEndpoint = endpoint;
      espejoInicio ??= DateTime.now();
      notifyListeners();
      return;
    }
    try {
      await auth.loadTokens();
    } catch (e) {
      espejoError = 'no abre tokens: $e';
      notifyListeners();
      return;
    }
    if (auth.tokens == null) {
      espejoError = 'no autenticado en Colab: hacé login primero';
      notifyListeners();
      return;
    }
    if (pingActivo && activeEndpoint != endpoint) pingDart.stop();
    pingDart.onTick = _sincronizar;
    pingDart.onDesconectado = _alDesconectar;
    _pingOkVisto = 0;
    pingDart.start(endpoint);
    activeEndpoint = endpoint;
    espejoInicio = DateTime.now();
    espejoPings = pingDart.pingOk;
    espejoError = '';
    espejoUltimoPing = '';
    espejoDart = '';
    _sincronizar();
  }

  /// Frena el ping (Dart + nativo) sin soltar la sesión.
  Future<void> detenerPing() async {
    try {
      pingDart.stop();
    } catch (_) {}
    try {
      await Nativo.stopPing();
    } catch (_) {}
    activeEndpoint = null;
    espejoInicio = null;
    espejoDart = '';
    notifyListeners();
  }

  /// Desconecta de verdad: suelta la sesión en Colab y frena su ping.
  Future<void> desconectarSesion(String endpoint) async {
    if (demo) {
      _demoTimer?.cancel();
      _demoTimer = null;
      sesiones = sesiones.where((s) => s.endpoint != endpoint).toList();
      if (activeEndpoint == endpoint) {
        activeEndpoint = null;
        espejoInicio = null;
      }
      notifyListeners();
      return;
    }
    await sesionesApi.unassign(endpoint);
    if (activeEndpoint == endpoint) await detenerPing();
    sesiones = sesiones.where((s) => s.endpoint != endpoint).toList();
    notifyListeners();
    await refrescarEstado();
  }

  /// Reinicia: suelta la sesión y crea otra del mismo tipo, con ping.
  /// Devuelve la sesión nueva.
  Future<ColabSession> reiniciarSesion(ColabSession vieja) async {
    if (demo) {
      await desconectarSesion(vieja.endpoint);
      demo = false;
      activarDemo();
      return sesiones.first;
    }
    final accel = vieja.aceleradorElegible;
    await desconectarSesion(vieja.endpoint);
    final nueva = await sesionesApi.assign(accel: accel);
    await refrescarEstado();
    if (!sesiones.any((s) => s.endpoint == nueva.endpoint)) {
      registrarSesiones([...sesiones, nueva]);
    }
    await startKeepAlive(nueva.endpoint);
    return nueva;
  }

  /// Vuelca el estado vivo del ping Dart al espejo que lee la UI.
  void _sincronizar() {
    final eN = pingDart.errNuestro;
    final eC = pingDart.errCli;
    espejoDart = 'dart nuestro ${pingDart.okNuestro}'
        '${eN.isEmpty ? '' : ' [$eN]'}'
        ' · cli ${pingDart.okCli}'
        '${eC.isEmpty ? '' : ' [$eC]'}';
    espejoPings = pingDart.pingOk;
    if (pingDart.pingOk > _pingOkVisto) {
      pingsTotales += pingDart.pingOk - _pingOkVisto;
      _pingOkVisto = pingDart.pingOk;
    }
    final log = pingDart.historial;
    if (log.isNotEmpty) espejoUltimoPing = log.last;
    espejoError = (eN.isNotEmpty && eC.isNotEmpty) ? 'ping: $eN · $eC' : '';
    notifyListeners();
  }

  void _alDesconectar(String endpoint, String motivo) {
    espejoUltimoEndpoint = endpoint;
    activeEndpoint = null;
    espejoInicio = null;
    // Después de sincronizar, para que el motivo no lo pise el espejo.
    _sincronizar();
    espejoError = 'paró: $motivo';
    notifyListeners();
  }

  /// Relee el espejo del ping.
  Future<void> refrescarEspejo() async {
    if (demo) return;
    if (!pingActivo) {
      if (pingDart.isRunning) _sincronizar();
      return;
    }
    _sincronizar();
    if (!pingDart.isRunning) {
      // Se cortó solo (límite 24h o stop): reflejarlo.
      espejoUltimoEndpoint = activeEndpoint ?? espejoUltimoEndpoint;
      activeEndpoint = null;
      espejoInicio = null;
      notifyListeners();
    }
  }
}
