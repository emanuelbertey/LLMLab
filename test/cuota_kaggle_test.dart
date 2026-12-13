import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/kaggle/cuota_kaggle.dart';

void main() {
  test('parsea la cuota real de Kaggle a horas legibles', () {
    final q = CuotaKaggle.fromJson({
      'quotaRefreshTime': '2026-12-19T00:00:00Z',
      'gpuQuota': {
        'timeUsed': '0s',
        'timeReserved': '0s',
        'totalTimeAllowed': '108000s',
        'minimumTimeAllowed': '10800s',
        'hasEverRun': true,
      },
      'tpuQuota': {
        'timeUsed': '0s',
        'timeReserved': '0s',
        'totalTimeAllowed': '72000s',
        'minimumTimeAllowed': '7200s',
      },
    });
    expect(q.valida, isTrue);
    expect(q.gpu!.texto, '0 / 30 h');
    expect(q.tpu!.texto, '0 / 20 h');
    expect(q.gpu!.fraccion, 0);
    expect(q.texto, 'GPU 0 / 30 h usadas · TPU 0 / 20 h usadas · '
        'renueva 2026-12-19');
  });

  test('formato inesperado no es válido', () {
    expect(CuotaKaggle.fromJson({'otra': 'cosa'}).valida, isFalse);
  });
}
