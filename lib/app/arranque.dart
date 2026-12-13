import 'package:flutter/material.dart';

import '../services/clave_sesion.dart';
import '../services/colab_service.dart';
import '../services/settings.dart';
import 'ajustes_api.dart';
import 'dev_cli.dart';
import 'i18n.dart';
import 'app.dart';

/// Pide la pass al iniciar y recién ahí arranca la app.
///
/// La pass vive solo en memoria ([ClaveSesion]): abre `app.db`, cifra las
/// credenciales de Colab y las claves de API.
class Arranque extends StatefulWidget {
  const Arranque({super.key, this.dev = const DevCli()});

  final DevCli dev;

  @override
  State<Arranque> createState() => _ArranqueState();
}

class _ArranqueState extends State<Arranque> {
  final _pass = TextEditingController();
  bool _listo = false;
  bool _cargando = false;
  String? _error;

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Idioma por defecto ya, para que esta pantalla no muestre las
    // claves; al entrar se recarga con el idioma persistido.
    I18n.instance.cargar();
    if (widget.dev.dev) {
      _pass.text = DevCli.passDev;
      WidgetsBinding.instance.addPostFrameCallback((_) => _entrar());
    }
  }

  Future<void> _entrar() async {
    final pass = _pass.text.trim();
    if (pass.isEmpty) {
      setState(() => _error = t('app.pone_pass'));
      return;
    }
    ClaveSesion.poner(pass);
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await Settings.instance.load();
      await I18n.instance.cargar();
      await AjustesApi.instancia.cargar();
      if (widget.dev.dev) {
        final d = widget.dev;
        final a = AjustesApi.instancia;
        if (d.apiKey != null) a.apiKey = d.apiKey!;
        if (d.kaggleToken != null) a.kaggleKey = d.kaggleToken!;
        if (d.hfToken != null) a.hfToken = d.hfToken!;
        if (d.kaggleUser != null) a.kaggleUser = d.kaggleUser!;
        if (d.baseUrl != null) a.baseUrl = d.baseUrl!;
        if (d.modelo != null) a.modelo = d.modelo!;
        await a.guardar();
        // Demo Colab sin cuenta: solo --dev, nunca en uso normal.
        ColabService().activarDemo();
      }
      if (!mounted) return;
      setState(() => _listo = true);
    } catch (e) {
      ClaveSesion.olvidar();
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = t('app.no_se_pudo_abrir', {'error': e});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_listo) return const LlmLabApp();
    final esquema = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4F8CFF), brightness: Brightness.dark);
    return ListenableBuilder(
      listenable: I18n.instance,
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorScheme: esquema),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.science_rounded, size: 56),
                  const SizedBox(height: 8),
                  const Text('lmmlab',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(t('app.pass_sesion'),
                      style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pass,
                    obscureText: true,
                    autofocus: true,
                    onSubmitted: (_) => _entrar(),
                    decoration: InputDecoration(
                        labelText: t('app.pass'),
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _cargando ? null : _entrar,
                      icon: const Icon(Icons.lock_open_rounded),
                      label:
                          Text(_cargando ? t('app.abriendo') : t('app.entrar')),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
