import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Envoltorio mínimo de una base SQLite propia (`<nombre>.db` en
/// appSupport/db). Valores siempre por `?`.
///
/// [abrir] acepta una [clave]: si el SQLite compilado soporta cifrado
/// (sqlite3mc) el archivo queda cifrado con ella; si no, el PRAGMA se
/// ignora y la base queda en plano. Leer con la clave equivocada lanza.
class CajaSql {
  Database? _db;

  /// Acceso directo para operar (el dueño gestiona abrir/cerrar).
  Database get db {
    final d = _db;
    if (d == null) throw StateError('caja: no hay db abierta');
    return d;
  }

  bool get abierta => _db != null;

  static final _validoNombre = RegExp(r'^[A-Za-z0-9_-]{1,40}$');
  static final _validoId = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  /// Abre (o crea) `<nombre>.db`. Con [clave] no vacía aplica cifrado.
  Future<void> abrir(String nombre, {String clave = ''}) async {
    if (!_validoNombre.hasMatch(nombre)) {
      throw ArgumentError('caja: nombre inválido "$nombre"');
    }
    cerrar();
    final dir = await getApplicationSupportDirectory();
    final carpeta = Directory('${dir.path}/db');
    await carpeta.create(recursive: true);
    final ruta = '${carpeta.path}/$nombre.db';
    Database? nueva;
    try {
      nueva = sqlite3.open(ruta);
      if (clave.isNotEmpty) {
        final k = clave.replaceAll("'", "''");
        nueva.execute("PRAGMA key = '$k';");
      }
      // Fuerza a SQLite a leer la cabecera: con clave mala, esto lanza.
      nueva.select('SELECT count(*) AS n FROM sqlite_master;');
      _db = nueva;
    } catch (e) {
      try {
        nueva?.dispose();
      } catch (_) {}
      _db = null;
      throw StateError('caja: no abre "$nombre.db": $e');
    }
  }

  void cerrar() {
    try {
      _db?.dispose();
    } catch (_) {}
    _db = null;
  }

  /// Crea la tabla si no existe. Agrega `id INTEGER PRIMARY KEY` si el
  /// mapa no trae una columna `id` (para poder ordenar por id).
  void crearTabla(String tabla, Map<String, String> campos) {
    _exigirId('tabla', tabla);
    if (campos.isEmpty) {
      throw ArgumentError('caja: crearTabla "$tabla" sin campos');
    }
    final cols = <String>[];
    if (!campos.keys.any((c) => c.toLowerCase() == 'id')) {
      cols.add('"id" INTEGER PRIMARY KEY AUTOINCREMENT');
    }
    campos.forEach((campo, tipo) {
      _exigirId('campo', campo);
      cols.add('"$campo" $tipo');
    });
    db.execute(
        'CREATE TABLE IF NOT EXISTS "$tabla" (${cols.join(', ')});');
  }

  /// Inserta un lote en una transacción. Devuelve los rowids.
  List<int> agregarLote(String tabla, List<Map<String, Object?>> filas) {
    _exigirId('tabla', tabla);
    if (filas.isEmpty) return [];
    final ids = <int>[];
    db.execute('BEGIN;');
    try {
      for (final f in filas) {
        for (final c in f.keys) {
          _exigirId('campo', c);
        }
        final cols = f.keys.map((c) => '"$c"').join(', ');
        final marcas = List.filled(f.length, '?').join(', ');
        db.execute(
            'INSERT INTO "$tabla" ($cols) VALUES ($marcas);', [...f.values]);
        ids.add(db.lastInsertRowId);
      }
      db.execute('COMMIT;');
      return ids;
    } catch (_) {
      try {
        db.execute('ROLLBACK;');
      } catch (_) {}
      rethrow;
    }
  }

  /// Todas las filas de [tabla] ordenadas por [por].
  List<Map<String, Object?>> listar(String tabla,
      {String por = 'id', bool asc = true}) {
    _exigirId('tabla', tabla);
    _exigirId('orden', por);
    final rs = db.select(
        'SELECT * FROM "$tabla" ORDER BY "$por" ${asc ? 'ASC' : 'DESC'};');
    return [
      for (final f in rs) {for (final c in rs.columnNames) c: f[c]}
    ];
  }

  static void _exigirId(String que, String v) {
    if (!_validoId.hasMatch(v)) {
      throw ArgumentError('caja: $que inválido "$v"');
    }
  }
}
