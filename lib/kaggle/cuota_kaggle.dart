/// Cuota semanal de aceleradores de Kaggle, parseada a horas
/// legibles. La API devuelve duraciones protobuf como "108000s";
/// eso nunca se muestra crudo en la GUI.
class CuotaAcelerador {
  final double usadosSegundos;
  final double totalSegundos;

  const CuotaAcelerador(this.usadosSegundos, this.totalSegundos);

  double get usadosHoras => usadosSegundos / 3600;
  double get totalHoras => totalSegundos / 3600;
  double get quedanHoras =>
      (totalHoras - usadosHoras).clamp(0, double.infinity);
  double get fraccion =>
      totalSegundos <= 0 ? 0 : (usadosSegundos / totalSegundos).clamp(0, 1);

  String get texto => '${_horas(usadosHoras)} / ${_horas(totalHoras)} h';

  static String _horas(double h) =>
      h == h.roundToDouble() ? '${h.round()}' : h.toStringAsFixed(1);
}

class CuotaKaggle {
  final CuotaAcelerador? gpu;
  final CuotaAcelerador? tpu;
  final DateTime? renueva;

  const CuotaKaggle({this.gpu, this.tpu, this.renueva});

  bool get valida => gpu != null || tpu != null;

  String get texto {
    final partes = [
      if (gpu != null) 'GPU ${gpu!.texto} usadas',
      if (tpu != null) 'TPU ${tpu!.texto} usadas',
      if (renueva != null)
        'renueva ${renueva!.year.toString().padLeft(4, '0')}-'
            '${renueva!.month.toString().padLeft(2, '0')}-'
            '${renueva!.day.toString().padLeft(2, '0')}',
    ];
    return partes.join(' · ');
  }

  static double? _segundos(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) {
      final m = RegExp(r'^([\d.]+)s$').firstMatch(v.trim());
      if (m != null) return double.tryParse(m.group(1)!);
    }
    return null;
  }

  static CuotaAcelerador? _acelerador(Object? v) {
    if (v is! Map) return null;
    final usados = _segundos(v['timeUsed']);
    final total = _segundos(v['totalTimeAllowed']);
    if (usados == null || total == null) return null;
    return CuotaAcelerador(usados, total);
  }

  factory CuotaKaggle.fromJson(Map<String, dynamic> q) => CuotaKaggle(
        gpu: _acelerador(q['gpuQuota']),
        tpu: _acelerador(q['tpuQuota']),
        renueva: DateTime.tryParse('${q['quotaRefreshTime'] ?? ''}'),
      );
}
