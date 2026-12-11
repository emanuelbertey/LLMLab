import 'package:flutter/services.dart';

import '../colab_task_models.dart';

/// Plantilla lista para crear una [ColabTask] (modo prefab).
///
/// El código Python vive en `assets/prefabs/` y se carga on-demand: una
/// sola fuente de verdad y cada prefab es un archivo chico.
class PrefabColab {
  final String id;
  final String nombre;
  final String descripcion;

  /// Formato del argumento que se muestra al enviar.
  final String ayuda;

  /// Una caja editable por línea del argumento (vacío = sin argumento).
  final List<String> campos;

  /// Ruta del script Python en assets.
  final String asset;

  const PrefabColab({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.asset,
    this.ayuda = '',
    this.campos = const [],
  });

  bool get pideArgumento => campos.isNotEmpty;

  Future<ColabTask> aTarea() async => ColabTask(
        id: 'prefab-$id-${taskUid()}',
        nombre: nombre,
        code: await rootBundle.loadString(asset),
        hasArg: pideArgumento,
        ayuda: ayuda,
        campos: campos,
      );
}
