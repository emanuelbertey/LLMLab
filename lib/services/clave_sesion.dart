/// Pass de la sesión actual, pedida al iniciar la app.
///
/// Vive solo en memoria: nunca se escribe en disco. La usan [AppDb]
/// (cifrado de `app.db`) y [CryptoVault] (claves de API y cuentas).
abstract final class ClaveSesion {
  static String _clave = '';

  static String get clave => _clave;

  static bool get hay => _clave.isNotEmpty;

  static void poner(String valor) => _clave = valor.trim();

  static void olvidar() => _clave = '';
}
