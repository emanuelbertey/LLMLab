import 'package:flutter/material.dart';

/// Candado con PIN, SOLO en memoria RAM.
///
/// No es la pass de cifrado de tareas ni se pide al entrar a ninguna
/// pantalla: se activa únicamente tocando el candado. Activado,
/// bloquea cambios (editar, borrar, cancelar) para no tocar nada sin
/// querer mientras algo ejecuta. Para desactivarlo hay que ingresar
/// el mismo PIN. El PIN nunca se escribe en disco ni en logs: vive
/// en esta instancia mientras la app está abierta y se pierde al
/// cerrarla.
class CandadoPin {
  CandadoPin._();

  /// Un solo candado para Tareas y Colab Python.
  static final CandadoPin instancia = CandadoPin._();

  /// Para tests: instancia aislada, sin tocar la compartida.
  factory CandadoPin.nuevo() => CandadoPin._();

  String _pin = '';

  bool get bloqueado => _pin.isNotEmpty;

  /// Activa el candado con [pin]. false si el PIN está vacío o ya
  /// estaba bloqueado.
  bool activar(String pin) {
    if (pin.isEmpty || bloqueado) return false;
    _pin = pin;
    return true;
  }

  /// Desactiva solo con el mismo PIN. false si no coincide.
  bool desbloquear(String pin) {
    if (!bloqueado || pin != _pin) return false;
    _pin = '';
    return true;
  }
}

/// Diálogo de PIN. null = canceló.
Future<String?> pedirPin(
  BuildContext context, {
  required String titulo,
  required String accion,
}) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'El PIN vive solo en memoria RAM mientras la app está '
            'abierta. No se guarda en disco.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            obscureText: true,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'PIN', border: OutlineInputBorder()),
            onSubmitted: (_) => Navigator.pop(ctx, true),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(accion)),
      ],
    ),
  );
  final v = ctrl.text;
  ctrl.dispose();
  if (ok != true) return null;
  return v;
}

/// Toca el candado: si está abierto pide crear PIN y bloquea; si
/// está bloqueado pide el mismo PIN para desbloquear.
/// Devuelve true si el estado cambió.
Future<bool> alternarCandado(
  BuildContext context, {
  CandadoPin? candado,
}) async {
  final c = candado ?? CandadoPin.instancia;
  if (!c.bloqueado) {
    final pin = await pedirPin(context,
        titulo: 'Activar candado', accion: 'Bloquear');
    if (pin == null || !context.mounted) return false;
    if (!c.activar(pin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PIN vacío: no se bloqueó nada')),
      );
      return false;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text(
              'Candado activado: no se puede editar, borrar ni cancelar')),
    );
    return true;
  }
  final pin = await pedirPin(context,
      titulo: 'Desactivar candado', accion: 'Desbloquear');
  if (pin == null || !context.mounted) return false;
  if (!c.desbloquear(pin)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PIN incorrecto: sigue bloqueado')),
    );
    return false;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Candado desactivado')),
  );
  return true;
}

/// Botón de candado para AppBar. [onCambio] refresca la pantalla.
class BotonCandado extends StatelessWidget {
  final VoidCallback onCambio;
  const BotonCandado({super.key, required this.onCambio});

  @override
  Widget build(BuildContext context) {
    final bloqueado = CandadoPin.instancia.bloqueado;
    return IconButton(
      tooltip: bloqueado
          ? 'Candado activado: tocá para desbloquear con PIN'
          : 'Activar candado con PIN (solo RAM)',
      onPressed: () async {
        if (await alternarCandado(context)) onCambio();
      },
      icon: Icon(
        bloqueado ? Icons.lock : Icons.lock_open_outlined,
        size: 20,
        color: bloqueado ? Colors.amberAccent : null,
      ),
    );
  }
}

/// Aviso visible cuando el candado está activado.
class AvisoCandado extends StatelessWidget {
  const AvisoCandado({super.key});

  @override
  Widget build(BuildContext context) {
    if (!CandadoPin.instancia.bloqueado) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.amber.shade900.withValues(alpha: .35),
      child: const Row(
        children: [
          Icon(Icons.lock, size: 16, color: Colors.amberAccent),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Candado activado: no se puede editar, borrar ni cancelar. '
              'Tocá el candado e ingresá el PIN para desbloquear.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
