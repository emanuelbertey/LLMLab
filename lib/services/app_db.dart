import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'clave_sesion.dart';

/// Base local de la app (`app.db` en appSupport) con una tabla KV.
///
/// La clave de cifrado es la pass de la sesión ([ClaveSesion]), pedida
/// al iniciar: nunca queda una clave fija en el código. Si el SQLite
/// compilado no soporta sqlite3mc, los PRAGMA se ignoran y la base queda
/// en plano.
abstract final class AppDb {
  /// Ruta de otro SQL de cuenta (elegida en Ajustes). Vacía = el `app.db`
  /// de appSupport. Se carga al arrancar desde `Settings.sqlCuentaRuta`.
  static String rutaAlterna = '';

  /// Abre (o crea) `app.db` y asegura la tabla `kv`.
  static Future<Database> abrirDb() async {
    final clave = ClaveSesion.clave;
    if (clave.isEmpty) {
      throw StateError('app.db: falta la pass de la sesión');
    }
    // PRAGMA no admite parámetros: se escapa la comilla simple.
    final escapada = clave.replaceAll("'", "''");
    final ruta = await rutaDb();

    // 1) Intentar cifrada (solo funciona si hay sqlite3mc).
    Database? cifrada;
    try {
      cifrada = sqlite3.open(ruta);
      cifrada.execute("PRAGMA cipher = 'chacha20';");
      cifrada.execute("PRAGMA key = '$escapada';");
      cifrada.select('SELECT count(*) AS n FROM sqlite_master;');
      cifrada.execute(
          'CREATE TABLE IF NOT EXISTS kv(clave TEXT PRIMARY KEY, datos BLOB);');
      return cifrada;
    } catch (_) {
      try {
        cifrada?.dispose();
      } catch (_) {}
    }

    // 2) Sin cifrado: build estándar o base que ya estaba en plano.
    final db = sqlite3.open(ruta);
    try {
      db.execute(
          'CREATE TABLE IF NOT EXISTS kv(clave TEXT PRIMARY KEY, datos BLOB);');
      db.select('SELECT count(*) AS n FROM sqlite_master;');
      return db;
    } catch (e) {
      try {
        db.dispose();
      } catch (_) {}
      throw StateError('app.db: no abre "$ruta": $e');
    }
  }

  /// Ruta del SQL de cuenta en uso: la elegida en Ajustes o el `app.db`
  /// por defecto de appSupport.
  static Future<String> rutaDb() async {
    final r = rutaAlterna.trim();
    if (r.isNotEmpty) return r;
    final dir = await getApplicationSupportDirectory();
    return '${dir.path}/app.db';
  }

  /// Copia el SQL de cuenta en uso a [destino] (un archivo). Si la base
  /// está abierta en otro lado, el destino es una copia consistente del
  /// archivo en disco. Devuelve la ruta escrita.
  static Future<String> copiarA(String destino) async {
    final origen = await rutaDb();
    final f = File(origen);
    if (!await f.exists()) {
      throw StateError('app.db: no existe "$origen"');
    }
    final d = File(destino);
    await d.parent.create(recursive: true);
    await f.copy(destino);
    return destino;
  }

  /// Bytes guardados para [clave], o null si no hay fila.
  static Future<Uint8List?> leer(String clave) async {
    final db = await abrirDb();
    try {
      final r = db.select('SELECT datos FROM kv WHERE clave = ?;', [clave]);
      if (r.isEmpty) return null;
      final v = r.first['datos'];
      if (v is Uint8List) return v;
      if (v is List) return Uint8List.fromList(v.cast<int>());
      return null;
    } finally {
      db.dispose();
    }
  }

  /// Guarda (o pisa) los bytes de [clave].
  static Future<void> guardar(String clave, Uint8List datos) async {
    final db = await abrirDb();
    try {
      db.execute(
          'INSERT OR REPLACE INTO kv(clave, datos) VALUES (?, ?);',
          [clave, datos]);
    } finally {
      db.dispose();
    }
  }

  /// Borra [clave] (si no existe, nada).
  static Future<void> borrar(String clave) async {
    final db = await abrirDb();
    try {
      db.execute('DELETE FROM kv WHERE clave = ?;', [clave]);
    } finally {
      db.dispose();
    }
  }
}
