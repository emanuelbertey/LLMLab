import 'package:flutter/services.dart';

/// Un ejemplo (script Python o notebook) que se puede enviar como kernel
/// a Colab o Kaggle. El código vive en `assets/ejemplos/` y este catálogo
/// solo lo describe: una sola fuente de verdad para la app y los archivos.
class EjemploKernel {
  final String id;
  final String nombre;
  final String descripcion;
  final String asset;
  final bool notebook;
  final Set<String> plataformas;

  const EjemploKernel({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.asset,
    required this.notebook,
    required this.plataformas,
  });

  bool vaA(String plataforma) => plataformas.contains(plataforma);
}

const ejemplosKernel = <EjemploKernel>[
  EjemploKernel(
    id: 'colab-hola',
    nombre: 'Hola mundo',
    descripcion: 'Inspecciona el entorno (Python, SO, GPU). Sirve en Colab y Kaggle.',
    asset: 'assets/ejemplos/colab_hola.py',
    notebook: false,
    plataformas: {'colab', 'kaggle'},
  ),
  EjemploKernel(
    id: 'colab-traducir',
    nombre: 'Traducir dataset',
    descripcion: 'Traduce un JSONL y valida por retrotraducción. Deja dataset_es.jsonl.',
    asset: 'assets/ejemplos/colab_traducir.ipynb',
    notebook: true,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-bajar-hf',
    nombre: 'Bajar dataset de Hugging Face',
    descripcion: 'Descarga un archivo de un dataset de HF a /content. Editá DATASET_ID y ARCHIVO.',
    asset: 'assets/ejemplos/colab_bajar_hf.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-limpiar',
    nombre: 'Limpiar un JSONL',
    descripcion: 'Quita filas vacías y duplicadas de dataset.jsonl; deja dataset_limpio.jsonl.',
    asset: 'assets/ejemplos/colab_limpiar.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-stats',
    nombre: 'Estadísticas del JSONL',
    descripcion: 'Filas, campos y largos (caracteres/palabras) de instruction y output.',
    asset: 'assets/ejemplos/colab_stats.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-traducir-local',
    nombre: 'Traducir sin API (MarianMT)',
    descripcion: 'Traduce el output EN→ES con un modelo local de HF; deja dataset_es.jsonl.',
    asset: 'assets/ejemplos/colab_traducir_local.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-generar',
    nombre: 'Generar texto con GPT-2',
    descripcion: 'Genera continuaciones desde tus prompts y las guarda como generado.jsonl.',
    asset: 'assets/ejemplos/colab_generar.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-bajar-hf',
    nombre: 'Bajar dataset de Hugging Face',
    descripcion: 'Descarga un archivo de un dataset de HF a /content. Editá DATASET_ID y ARCHIVO.',
    asset: 'assets/ejemplos/colab_bajar_hf.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-limpiar',
    nombre: 'Limpiar un JSONL',
    descripcion: 'Quita filas vacías y duplicadas de dataset.jsonl; deja dataset_limpio.jsonl.',
    asset: 'assets/ejemplos/colab_limpiar.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-stats',
    nombre: 'Estadísticas del JSONL',
    descripcion: 'Filas, campos y largos (caracteres/palabras) de instruction y output.',
    asset: 'assets/ejemplos/colab_stats.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-traducir-local',
    nombre: 'Traducir sin API (MarianMT)',
    descripcion: 'Traduce el output EN→ES con un modelo local de HF; deja dataset_es.jsonl.',
    asset: 'assets/ejemplos/colab_traducir_local.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-generar',
    nombre: 'Generar texto con GPT-2',
    descripcion: 'Genera continuaciones desde tus prompts y las guarda como generado.jsonl.',
    asset: 'assets/ejemplos/colab_generar.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'colab-rango',
    nombre: 'Bajar bloque por rango (Wikipedia)',
    descripcion: 'Trae solo el bloque N (MB) del stream, salteando los anteriores. Deja rango_N.txt.',
    asset: 'assets/ejemplos/colab_rango.py',
    notebook: false,
    plataformas: {'colab'},
  ),
  EjemploKernel(
    id: 'kaggle-entrenar',
    nombre: 'Entrenar modelo',
    descripcion: 'Lee /kaggle/input y entrena un clasificador; guarda modelo.pkl.',
    asset: 'assets/ejemplos/kaggle_entrenar.py',
    notebook: false,
    plataformas: {'kaggle'},
  ),
  EjemploKernel(
    id: 'kaggle-kernel',
    nombre: 'Notebook Kaggle',
    descripcion: 'Notebook que entrena en /kaggle/working (dataset de entrada opcional).',
    asset: 'assets/ejemplos/kaggle_kernel.ipynb',
    notebook: true,
    plataformas: {'kaggle'},
  ),
];

/// Carga el código del ejemplo desde los assets.
Future<String> cargarEjemplo(EjemploKernel e) => rootBundle.loadString(e.asset);
