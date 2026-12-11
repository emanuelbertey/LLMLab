import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Cifrado mínimo de datos con pass: AES-256-GCM y clave derivada por
/// PBKDF2-HMAC-SHA256.
///
/// Formato propio (v1), todo bytes:
///   [1B versión=1][16B salt][12B nonce][ciphertext][16B tag]
///
/// [decrypt] devuelve null si la pass no corresponde o los datos fueron
/// alterados (el tag de GCM lo detecta).
abstract final class CryptoVault {
  static const int _version = 1;
  static const int _saltLen = 16;
  static const int _iteraciones = 120000;

  static final AesGcm _aes = AesGcm.with256bits();
  static final Pbkdf2 _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iteraciones,
    bits: 256,
  );

  static Future<SecretKey> _clave(String pass, List<int> salt) =>
      _pbkdf2.deriveKey(
        secretKey: SecretKey(utf8.encode(pass)),
        nonce: salt,
      );

  static Uint8List _aleatorio(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
  }

  /// Cifra [plano] con [pass].
  static Future<Uint8List> encrypt(Uint8List plano, String pass) async {
    final salt = _aleatorio(_saltLen);
    final nonce = _aes.newNonce();
    final clave = await _clave(pass, salt);
    final caja = await _aes.encrypt(plano, secretKey: clave, nonce: nonce);

    final salida = <int>[]
      ..add(_version)
      ..addAll(salt)
      ..addAll(nonce)
      ..addAll(caja.cipherText)
      ..addAll(caja.mac.bytes);
    return Uint8List.fromList(salida);
  }

  /// Descifra lo que produjo [encrypt]. null si no abre con [pass].
  static Future<Uint8List?> decrypt(Uint8List datos, String pass) async {
    const cabecera = 1 + _saltLen + 12;
    const tag = 16;
    if (datos.length < cabecera + tag) return null;
    if (datos[0] != _version) return null;

    try {
      var off = 1;
      final salt = Uint8List.sublistView(datos, off, off + _saltLen);
      off += _saltLen;
      final nonce = Uint8List.sublistView(datos, off, off + 12);
      off += 12;
      final cifrado = Uint8List.sublistView(datos, off, datos.length - tag);
      final mac = Mac(Uint8List.sublistView(datos, datos.length - tag));

      final clave = await _clave(pass, salt);
      final claro = await _aes.decrypt(
        SecretBox(cifrado, mac: mac, nonce: nonce),
        secretKey: clave,
      );
      return Uint8List.fromList(claro);
    } catch (_) {
      return null;
    }
  }
}
