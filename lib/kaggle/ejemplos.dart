import 'dart:io';

import 'kaggle_service.dart';

/// Ejemplos de uso para el otro agente. Todos aceptan la cuenta de
/// Kaggle por parámetro (`KaggleCuenta(user, key)`); no hay claves
/// en el código. Ver `README.md` de esta carpeta para el detalle de
/// la API y los errores típicos.

/// Valida la cuenta antes de trabajar.
Future<void> ejemploValidarCuenta(KaggleCuenta cuenta) async {
  final kaggle = KaggleService();
  try {
    await kaggle.validar(cuenta);
  } finally {
    kaggle.cerrar();
  }
}

/// Sube un JSONL como versión nueva de un dataset (o lo crea).
/// Devuelve el slug: la referencia es `{cuenta.user}/{slug}`.
Future<String> ejemploSubirDataset(KaggleCuenta cuenta, File jsonl) async {
  final kaggle = KaggleService();
  try {
    return await kaggle.subirDataset(
      cuenta: cuenta,
      titulo: 'mi dataset',
      archivo: jsonl,
      notas: 'jsonl traducido',
    );
  } finally {
    kaggle.cerrar();
  }
}

/// Sube un archivo como versión nueva de un modelo (o crea
/// modelo + instancia `main`, framework `other`).
Future<String> ejemploSubirModelo(KaggleCuenta cuenta, File pesos) async {
  final kaggle = KaggleService();
  try {
    return await kaggle.subirModelo(
      cuenta: cuenta,
      titulo: 'mi modelo',
      archivo: pesos,
      instanciaSlug: 'main',
      framework: 'other',
      notas: 'pesos v1',
    );
  } finally {
    kaggle.cerrar();
  }
}

/// Baja un JSONL de un dataset a disco (streaming).
Future<void> ejemploBajarDatasetJsonl(
    KaggleCuenta cuenta, String slug, File destino) async {
  final kaggle = KaggleService();
  try {
    await kaggle.descargarArchivoDataset(
      cuenta: cuenta,
      datasetSlug: slug,
      archivo: destino.uri.pathSegments.last,
      destino: destino,
    );
  } finally {
    kaggle.cerrar();
  }
}

/// Baja un archivo puntual de una versión de un modelo.
Future<void> ejemploBajarArchivoModelo(
    KaggleCuenta cuenta, String slugModelo, File destino) async {
  final kaggle = KaggleService();
  try {
    await kaggle.descargarArchivoModelo(
      cuenta: cuenta,
      modelSlug: slugModelo,
      framework: 'other',
      instanciaSlug: 'main',
      version: 1,
      archivo: destino.uri.pathSegments.last,
      destino: destino,
    );
  } finally {
    kaggle.cerrar();
  }
}

/// Lee solo los primeros 8 MiB de un archivo remoto (HTTP Range),
/// sin bajarlo entero.
Future<List<int>> ejemploLeerPrincipio(KaggleCuenta cuenta, String slug) async {
  final kaggle = KaggleService();
  try {
    return kaggle.leerRangoDataset(
      cuenta: cuenta,
      datasetSlug: slug,
      archivo: 'datos.jsonl',
      inicio: 0,
      largo: 8 * 1024 * 1024,
    );
  } finally {
    kaggle.cerrar();
  }
}
