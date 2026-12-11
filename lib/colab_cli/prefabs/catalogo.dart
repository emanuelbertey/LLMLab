import 'prefab_colab.dart';

/// Plantillas disponibles en el modo prefab.
const prefabsColab = <PrefabColab>[
  PrefabColab(
    id: 'hola-mundo',
    nombre: 'Hola mundo',
    descripcion: 'Imprime Python, SO y GPU. Para probar el runtime.',
    asset: 'assets/prefabs/hola_mundo.py',
  ),
  PrefabColab(
    id: 'lstm-char',
    nombre: 'CNN + LSTM char-level',
    descripcion: 'Entrena un modelo de caracteres y genera texto.',
    ayuda: 'Una línea por campo:\n1. texto de entrenamiento\n'
        '2. épocas\n3. caracteres a generar',
    campos: ['Texto', 'Épocas', 'Caracteres a generar'],
    asset: 'assets/prefabs/lstm_char.py',
  ),
];
