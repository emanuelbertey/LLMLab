import 'package:flutter_test/flutter_test.dart';
import 'package:lmmlab/app/ajustes_api.dart';

void main() {
  final a = AjustesApi.instancia;
  late List<PerfilModelo> perfilesPrevios;
  late String activoPrevio;

  setUp(() {
    perfilesPrevios = a.perfiles;
    activoPrevio = a.perfilActivoId;
  });

  tearDown(() {
    a.perfiles = perfilesPrevios;
    a.perfilActivoId = activoPrevio;
  });

  test('proveedor usa un perfil válido aunque el activo no lo sea', () {
    a.perfiles = [
      PerfilModelo(
        id: 'vacio',
        nombre: 'OpenRouter',
        baseUrl: 'https://openrouter.ai/api/v1',
        modelo: '',
      ),
      PerfilModelo(
        id: 'savant',
        nombre: 'savant',
        baseUrl: 'https://ejemplo.invalid/v1',
        modelo: 'subq-savant-1.4',
        apiKeys: ['clave-de-prueba'],
      ),
    ];
    a.perfilActivoId = 'vacio';

    final cfg = a.proveedor;
    expect(cfg.valido, isTrue);
    expect(cfg.modelo, 'subq-savant-1.4');
    // Y queda como activo, para que la UI lo refleje.
    expect(a.perfilActivoId, 'savant');
  });

  test('sin ningún perfil válido, proveedor sigue inválido', () {
    a.perfiles = [
      PerfilModelo(
        id: 'vacio',
        nombre: 'OpenRouter',
        baseUrl: 'https://openrouter.ai/api/v1',
        modelo: '',
      ),
    ];
    a.perfilActivoId = 'vacio';
    expect(a.proveedor.valido, isFalse);
  });
}
