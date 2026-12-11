import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../colab_cli/colab_dialog.dart';
import '../../ejemplos/catalogo.dart';

/// Cliente Colab: la implementación nativa en Dart está portada en
/// `lib/colab_cli` (auth, sesiones, runtime, tareas, SQL local) y los
/// ejemplos (scripts/notebooks) se pueden ver y copiar desde acá.
class ColabPantalla extends StatelessWidget {
  const ColabPantalla({super.key});

  Future<void> _ver(BuildContext context, EjemploKernel e) async {
    final codigo = await cargarEjemplo(e);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e.nombre),
        content: SizedBox(
          width: 640,
          height: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              codigo,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: codigo)),
            child: const Text('Copiar'),
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colab = ejemplosKernel.where((e) => e.vaA('colab')).toList();
    final scripts = colab.where((e) => !e.notebook).toList();
    final cuadernos = colab.where((e) => e.notebook).toList();

    Widget tarjeta(EjemploKernel e) => Card(
          child: ListTile(
            leading: Icon(
                e.notebook ? Icons.menu_book_rounded : Icons.terminal_rounded),
            title: Text(e.nombre),
            subtitle:
                Text(e.descripcion, style: const TextStyle(fontSize: 11)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _ver(context, e),
          ),
        );

    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Cliente Colab',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
        'Sesiones, keep-alive, tareas y cuaderno de celdas. Los ejemplos '
        'de abajo también se pueden enviar como kernel desde la pestaña Kaggle.',
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => showColabDialog(context),
        icon: const Icon(Icons.terminal_rounded),
        label: const Text('Abrir cliente Colab'),
      ),
      const SizedBox(height: 4),
      const Text(
        'Adentro: sesiones, keep-alive, tareas (script) y cuaderno de celdas.',
        style: TextStyle(fontSize: 11),
      ),
      if (scripts.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text('Scripts (.py)',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        for (final e in scripts) tarjeta(e),
      ],
      if (cuadernos.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text('Cuadernos (.ipynb)',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        for (final e in cuadernos) tarjeta(e),
      ],
      const SizedBox(height: 12),
      const Text('Tareas y celdas',
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Card(
        child: ListTile(
          leading: const Icon(Icons.playlist_add_rounded),
          title: const Text('Tareas (scripts en una sesión)'),
          subtitle: const Text(
              'Adentro del cliente: Abrir cliente Colab → una sesión → ⋮ → Tareas. '
              'Ahí creás, editás, duplicás y enviás plantillas Python a la celda viva.',
              style: TextStyle(fontSize: 11)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showColabDialog(context),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.terminal_rounded),
          title: const Text('Celdas (cuaderno Python)'),
          subtitle: const Text(
              'La celda viva como cuaderno: Abrir cliente Colab → una sesión → '
              'botón de terminal. Ahí ejecutás celda por celda.',
              style: TextStyle(fontSize: 11)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showColabDialog(context),
        ),
      ),
    ]);
  }
}
