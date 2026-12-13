import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/colab_service.dart';
import 'candado_pin.dart';
import 'cuaderno_json.dart';
import 'colab_runtime.dart';

void _copyText(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Copiado al portapapeles'),
        duration: Duration(seconds: 1)),
  );
}

class _Cell {
  final TextEditingController code;
  String output = '';
  bool running = false;
  String status = ''; // '', 'ok', 'error', 'running'

  _Cell([String initial = '']) : code = TextEditingController(text: initial);
}

/// Notebook simple: celdas Python ejecutadas en el kernel de Colab.
class ColabCellsScreen extends StatefulWidget {
  final String serverUrl;
  final String proxyToken;

  const ColabCellsScreen({
    super.key,
    required this.serverUrl,
    required this.proxyToken,
  });

  @override
  State<ColabCellsScreen> createState() => _ColabCellsScreenState();
}

class _ColabCellsScreenState extends State<ColabCellsScreen> {
  late final ColabRuntime _runtime;
  final List<_Cell> _cells = [];
  String _connStatus = 'Conectando...';
  bool _connected = false;
  bool _connecting = false;
  String? _lastConnError;
  int? _runningIndex;
  bool get _bloqueado => CandadoPin.instancia.bloqueado;

  static const _helloWorld = '''# Ejemplo de prueba
print("Hola Mundo desde Colab 🚀")
import sys
print("Python:", sys.version.split()[0])''';

  @override
  void initState() {
    super.initState();
    _runtime =
        ColabRuntime(serverUrl: widget.serverUrl, proxyToken: widget.proxyToken);
    // Input interactivo: cuando el kernel pide datos (input()), abrir diálogo.
    _runtime.onInputRequest = _askInput;
    // Celda de ejemplo precargada para probar al instante.
    _cells.add(_Cell(_helloWorld));
    if (ColabService().demo) {
      // Demo --dev: kernel simulado conectado, sin cuenta ni red.
      _connected = true;
      _connStatus = 'Kernel conectado · demo (--dev) · CPU Std';
      _cells.first.output =
          'Hola Mundo desde Colab 🚀\nPython: 3.12 (demo)';
      _cells.first.status = 'ok';
    } else {
      _connect();
    }
  }

  Future<String?> _askInput(String prompt, bool password) async {
    final ctrl = TextEditingController();
    String? value;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('El programa pide datos'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: password,
          decoration: InputDecoration(
            labelText: prompt.isEmpty ? 'Ingresá un valor:' : prompt,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Enviar')),
        ],
      ),
    );
    value = ctrl.text;
    ctrl.dispose();
    return value;
  }

  Future<void> _connect() async {
    try {
      await _runtime.start();
      setState(() {
        _connected = true;
        _connecting = false;
        _connStatus = 'Kernel conectado';
      });
    } catch (e) {
      setState(() {
        _connStatus = 'Error: $e';
        _connecting = false;
      });
      _lastConnError = e.toString();
    }
  }

  /// Manda input a mano a la celda en ejecución, aunque Colab no lo haya
  /// pedido (desbloquea celdas colgadas en input()). Si el kernel no está
  /// esperando nada, el mensaje se ignora del otro lado.
  Future<void> _sendManualInput() async {
    if (_runningIndex == null) return;
    final prompt = _runtime.waitingForInput && _runtime.lastInputPrompt.isNotEmpty
        ? _runtime.lastInputPrompt
        : 'Input manual (celda ${_runningIndex! + 1}):';
    final value = await _askInput(prompt, false);
    if (!mounted) return;
    final wasWaiting = _runtime.waitingForInput;
    _runtime.sendInput(value ?? '');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(wasWaiting
            ? 'Input enviado a la celda'
            : 'Enviado (el kernel no parecía esperar input)'),
        duration: const Duration(seconds: 2),
      ),
    );
    setState(() {});
  }

  Future<void> _runCell(int i) async {
    if (_bloqueado) return;
    final cell = _cells[i];
    if (!_connected || cell.running) return;
    setState(() {
      cell.running = true;
      cell.status = 'running';
      cell.output = '';
      _runningIndex = i;
    });
    try {
      if (ColabService().demo) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (mounted) {
          setState(() {
            cell.output =
                'Hola Mundo desde Colab 🚀\nPython: 3.12 (demo)';
            cell.status = 'ok';
          });
        }
        return;
      }
      final res = await _runtime.execute(
        cell.code.text,
        onTick: (partial) {
          // Salida EN VIVO: se pinta a medida que el kernel emite mensajes.
          if (partial.isNotEmpty && mounted) {
            setState(() => cell.output = partial);
          }
        },
      );
      setState(() {
        cell.output = res.output.isEmpty ? '(sin salida)' : res.output;
        cell.status = res.isError ? 'error' : 'ok';
      });
    } catch (e) {
      setState(() {
        cell.output = 'Error: $e';
        cell.status = 'error';
      });
    } finally {
      if (mounted) {
        setState(() {
          cell.running = false;
          _runningIndex = null;
        });
      }
    }
  }

  void _stopCell() {
    if (_bloqueado) return;
    _runtime.interruptCurrent();
  }

  void _avisoBloqueado() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text(
              'Candado activado: desbloqueá con el PIN para cambiar algo')),
    );
  }

  /// Guarda TODAS las celdas en un cuaderno JSON elegido por el
  /// usuario. Guardar no cambia nada: se permite con candado.
  Future<void> _guardarCuaderno() async {
    final texto = CuadernoJson.codificar([
      for (final c in _cells)
        CeldaCuaderno(
            codigo: c.code.text, salida: c.output, estado: c.status),
    ]);
    try {
      String? ruta;
      if (Platform.isAndroid) {
        ruta = await FilePicker.platform.saveFile(
          dialogTitle: 'Guardar cuaderno JSON',
          fileName: 'cuaderno_colab.json',
          bytes: Uint8List.fromList(utf8.encode(texto)),
        );
      } else {
        ruta = await FilePicker.platform.saveFile(
          dialogTitle: 'Guardar cuaderno JSON',
          fileName: 'cuaderno_colab.json',
        );
        if (ruta != null) {
          await File(ruta).writeAsString(texto);
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(ruta == null
                ? 'Guardado cancelado: no se escribió nada'
                : 'Cuaderno guardado: ${_cells.length} celdas en JSON')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error guardando cuaderno: $e')),
      );
    }
  }

  /// Abre un cuaderno JSON desde un archivo/carpeta y recupera las
  /// celdas. Reemplaza las actuales: bloqueado con candado.
  Future<void> _abrirCuaderno() async {
    if (_bloqueado) {
      _avisoBloqueado();
      return;
    }
    try {
      final r = await FilePicker.platform.pickFiles(
        dialogTitle: 'Abrir cuaderno JSON',
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (r == null || r.files.isEmpty) return;
      final f = r.files.single;
      final texto = f.bytes != null
          ? utf8.decode(f.bytes!)
          : await File(f.path!).readAsString();
      final celdas = CuadernoJson.decodificar(texto);
      if (!mounted) return;
      setState(() {
        for (final c in _cells) {
          c.code.dispose();
        }
        _cells
          ..clear()
          ..addAll([
            for (final c in celdas)
              _Cell(c.codigo)
                ..output = c.salida
                ..status = c.estado,
          ]);
        if (_cells.isEmpty) _cells.add(_Cell());
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('Cuaderno abierto: ${celdas.length} celdas recuperadas')),
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se abrió: ${e.message}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error abriendo cuaderno: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            'Colab Python ${_connected ? "●" : "○"}${ColabService().demo ? ' · demo (--dev)' : ''}'),
        actions: [
          if (_runningIndex != null) ...[
            IconButton(
              tooltip: 'Mandar input a la celda (aunque no lo pida)',
              onPressed: _sendManualInput,
              icon: const Icon(Icons.keyboard, color: Colors.amberAccent),
            ),
            IconButton(
              tooltip: 'Frenar celda',
              onPressed: _bloqueado ? null : _stopCell,
              icon: const Icon(Icons.stop, color: Colors.redAccent),
            ),
          ],
          IconButton(
            tooltip: 'Guardar cuaderno JSON (todas las celdas)',
            onPressed: _guardarCuaderno,
            icon: const Icon(Icons.save_alt),
          ),
          IconButton(
            tooltip: 'Abrir cuaderno JSON',
            onPressed: _abrirCuaderno,
            icon: const Icon(Icons.folder_open),
          ),
          BotonCandado(onCambio: () => setState(() {})),
          IconButton(
            tooltip: 'Nueva celda',
            onPressed: _bloqueado
                ? null
                : () => setState(() => _cells.add(_Cell())),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(_connected ? Icons.check_circle : Icons.error,
                    size: 14,
                    color: _connected ? Colors.greenAccent : Colors.redAccent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_connStatus,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis),
                ),
                if (_lastConnError != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Copiar error',
                    icon: const Icon(Icons.copy, size: 16),
                    onPressed: () => _copyText(context, _lastConnError!),
                  ),
                if (!_connected && !_connecting)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Reintentar conexión',
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: () {
                      setState(() {
                        _connStatus = 'Conectando...';
                        _lastConnError = null;
                        _connecting = true;
                      });
                      _connect();
                    },
                  ),
              ],
            ),
          ),
          AvisoCandado(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(children: [
              OutlinedButton.icon(
                onPressed: _guardarCuaderno,
                icon: const Icon(Icons.save_alt, size: 16),
                label: const Text('Guardar cuaderno JSON'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _abrirCuaderno,
                icon: const Icon(Icons.folder_open, size: 16),
                label: const Text('Abrir cuaderno JSON'),
              ),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _cells.length,
              itemBuilder: (context, i) {
                final cell = _cells[i];
                return Card(
                  color: const Color(0xFF0B1220),
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text('[${i + 1}]',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[500],
                                    fontFamily: 'monospace')),
                            const Spacer(),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: cell.running || !_connected || _bloqueado
                                  ? null
                                  : () => _runCell(i),
                              icon: cell.running
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.play_arrow,
                                      color: Colors.greenAccent),
                            ),
                            if (cell.running)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip:
                                    'Mandar input (aunque no lo pida)',
                                onPressed: _sendManualInput,
                                icon: const Icon(Icons.keyboard,
                                    size: 20,
                                    color: Colors.amberAccent),
                              ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: _cells.length <= 1 || _bloqueado
                                  ? null
                                  : () =>
                                      setState(() => _cells.removeAt(i)),
                              icon: const Icon(Icons.delete_outline,
                                  size: 20, color: Colors.redAccent),
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints:
                              const BoxConstraints(maxHeight: 320),
                          child: TextField(
                            controller: cell.code,
                            readOnly: _bloqueado,
                            maxLines: null,
                            expands: false,
                            style: const TextStyle(
                                fontSize: 13, fontFamily: 'monospace'),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: const Color(0xFF111827),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              hintText: 'Código Python...',
                            ),
                          ),
                        ),
                        if (cell.output.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            constraints:
                                const BoxConstraints(minHeight: 40),
                            padding:
                                const EdgeInsets.fromLTRB(8, 4, 4, 8),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: cell.status == 'error'
                                    ? Colors.redAccent.withValues(alpha: .4)
                                    : Colors.greenAccent
                                        .withValues(alpha: .25),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cell.output,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: cell.status == 'error'
                                        ? Colors.redAccent[100]
                                        : Colors.greenAccent[100],
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.bottomRight,
                                  child: IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Copiar salida',
                                    icon: const Icon(Icons.copy, size: 14),
                                    onPressed: () =>
                                        _copyText(context, cell.output),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _runtime.close();
    for (final c in _cells) {
      c.code.dispose();
    }
    super.dispose();
  }
}
