import 'dart:async';

import '../colab_cli/colab_auth.dart';
import '../colab_cli/colab_keep_alive.dart';

/// Servicio Colab: singleton que vive toda la vida de la app.
///
/// Auth + keep-alive en Dart puro. La UI solo lee de acá. El ping corre
/// cada 60s contra el endpoint activo (ver [ColabKeepAlive]) y deja su
/// log en [pingLog]; no hay notificaciones del sistema acá.
class ColabService {
  static final ColabService _instance = ColabService._();
  factory ColabService() => _instance;
  ColabService._();

  final ColabAuth auth = ColabAuth();

  /// Ping Dart puro (doble modo + reporte).
  late final ColabKeepAlive pingDart = ColabKeepAlive(auth);

  /// Duelo visible: ok/error por modo del ping Dart.
  String espejoDart = '';

  /// Historial del ping Dart (lo muestra el diálogo).
  List<String> get pingLog => pingDart.historial;

  bool _initialized = false;

  /// Cantidad de sesiones de Colab activas (para el panel de estado).
  int activeSessionCount = 0;

  /// Endpoint que se mantiene en ping (null = nada).
  String? activeEndpoint;

  /// Cuándo empezó el ping del endpoint activo (para el contador).
  DateTime? espejoInicio;

  /// Pings OK contados.
  int espejoPings = 0;

  /// Último error corto del ping ("" = bien).
  String espejoError = '';

  /// Endpoint que pineaba al cortarse (para desasignar la celda muerta).
  String espejoUltimoEndpoint = '';

  /// Log del último ping (código · latencia · hora).
  String espejoUltimoPing = '';

  /// true si hay algo en ping.
  bool get pingActivo => activeEndpoint != null && activeEndpoint!.isNotEmpty;

  Duration get espejoElapsed => espejoInicio != null
      ? DateTime.now().difference(espejoInicio!)
      : Duration.zero;

  // Autodetect desactivado: el ping es solo manual. Se deja el campo.
  bool autoDetect = false;

  /// Inicializar: carga tokens y sincroniza el espejo. Idempotente.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await auth.loadTokens();
    } catch (_) {}
    await refrescarEspejo();
  }

  /// Ping MANUAL: arranca el keep-alive Dart para [endpoint].
  Future<void> startKeepAlive(String endpoint) async {
    if (endpoint.isEmpty) return;
    try {
      await auth.loadTokens();
    } catch (e) {
      espejoError = 'no abre tokens: $e';
      return;
    }
    if (auth.tokens == null) {
      espejoError = 'no autenticado en Colab: hacé login primero';
      return;
    }
    if (pingActivo && activeEndpoint != endpoint) pingDart.stop();
    pingDart.onTick = _sincronizar;
    pingDart.onDesconectado = _alDesconectar;
    pingDart.start(endpoint);
    activeEndpoint = endpoint;
    espejoInicio = DateTime.now();
    espejoPings = pingDart.pingOk;
    espejoError = '';
    espejoUltimoPing = '';
    espejoDart = '';
    _sincronizar();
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
    final log = pingDart.historial;
    if (log.isNotEmpty) espejoUltimoPing = log.last;
    espejoError = (eN.isNotEmpty && eC.isNotEmpty) ? 'ping: $eN · $eC' : '';
  }

  void _alDesconectar(String endpoint, String motivo) {
    espejoUltimoEndpoint = endpoint;
    activeEndpoint = null;
    espejoInicio = null;
    // Después de sincronizar, para que el motivo no lo pise el espejo.
    _sincronizar();
    espejoError = 'paró: $motivo';
  }

  /// Relee el espejo del ping (lo llama el diálogo cada 5s).
  Future<void> refrescarEspejo() async {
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
    }
  }
}
