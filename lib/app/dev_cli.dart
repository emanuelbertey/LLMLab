import 'dart:io';

/// Flags de desarrollo (solo Linux/Windows; Android los rechaza).
///
///   --dev                      entra sin pedir pass (pass fija 1234)
///   --add-api-key <clave>      guarda la API key del proveedor
///   --add-kaggle-token <tok>   guarda el token de Kaggle
///   --add-hf-token <tok>       guarda el token de Hugging Face
///   --kaggle-user <usuario>    guarda el usuario de Kaggle
///   --api-base-url <url>       endpoint del proveedor
///   --api-modelo <modelo>      modelo del proveedor
///
/// Las claves solo se aplican con --dev y quedan cifradas como siempre.
class DevCli {
  const DevCli({
    this.dev = false,
    this.apiKey,
    this.kaggleToken,
    this.hfToken,
    this.kaggleUser,
    this.baseUrl,
    this.modelo,
  });

  final bool dev;
  final String? apiKey;
  final String? kaggleToken;
  final String? hfToken;
  final String? kaggleUser;
  final String? baseUrl;
  final String? modelo;

  static const passDev = '1234';

  static DevCli parse(List<String> args) {
    String? valor(String flag) {
      final i = args.indexOf(flag);
      if (i < 0 || i + 1 >= args.length) return null;
      return args[i + 1];
    }

    final dev = args.contains('--dev');
    if (dev && Platform.isAndroid) {
      stderr.writeln('--dev no esta disponible en Android');
      exit(64);
    }
    if (!dev) return const DevCli();
    return DevCli(
      dev: true,
      apiKey: valor('--add-api-key'),
      kaggleToken: valor('--add-kaggle-token'),
      hfToken: valor('--add-hf-token'),
      kaggleUser: valor('--kaggle-user'),
      baseUrl: valor('--api-base-url'),
      modelo: valor('--api-modelo'),
    );
  }
}
