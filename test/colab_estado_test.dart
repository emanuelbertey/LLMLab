import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/colab_cli/colab_sessions.dart';
import 'package:lmmlab/services/colab_service.dart';

void main() {
  group('tipo real de sesión Colab (sin inventar GPU)', () {
    test('sesión CPU de Emanuel: variant 0, Std', () {
      final s = ColabSession.fromJson({
        'endpoint': 'm-s-use5a0-1kb3uipjy7778',
        'variant': 0,
        'machineShape': 0,
      });
      expect(s.tipoLabel, 'CPU');
      expect(s.esGpu, isFalse);
      expect(s.formaLabel, 'Std');
      expect(s.aceleradorElegible, ColabAccelerator.cpu);
    });

    test('GPU T4 solo si Colab lo reporta', () {
      final s = ColabSession(
          endpoint: 'x', variant: 'GPU', accelerator: 'T4', machineShape: 1);
      expect(s.tipoLabel, 'GPU T4');
      expect(s.esGpu, isTrue);
      expect(s.formaLabel, 'High-RAM');
      expect(s.aceleradorElegible, ColabAccelerator.t4);
    });

    test('TPU y NONE', () {
      expect(ColabSession(endpoint: 'x', variant: 'TPU').tipoLabel, 'TPU');
      expect(
          ColabSession(endpoint: 'x', accelerator: 'NONE').tipoLabel, 'CPU');
    });
  });

  group('estado compartido ColabService', () {
    test('registrar sesiones se refleja y notifica', () {
      final svc = ColabService();
      var avisos = 0;
      void listener() => avisos++;
      svc.addListener(listener);
      svc.registrarSesiones([
        ColabSession(endpoint: 'm-s-use5a0-1kb3uipjy7778', variant: '0'),
      ]);
      expect(svc.haySesion, isTrue);
      expect(svc.sesionPrincipal?.endpoint, 'm-s-use5a0-1kb3uipjy7778');
      expect(svc.sesionPrincipal?.tipoLabel, 'CPU');
      expect(avisos, greaterThan(0));
      svc.registrarLogout();
      expect(svc.haySesion, isFalse);
      expect(svc.sesionPrincipal, isNull);
      svc.removeListener(listener);
    });

    test('contador de pings arranca en 0 sin sesión', () {
      expect(ColabService().pingsTotales, 0);
      expect(ColabService().pingLog, isEmpty);
    });
  });
}
