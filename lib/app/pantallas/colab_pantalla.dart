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
    final cs = Theme.of(context).colorScheme;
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

    Widget panel(List<Widget> hijos) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: hijos),
        );

    Widget chipInfo(IconData icono, String texto) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 18),
            const SizedBox(width: 6),
            Text(texto, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        );

    return Column(children: [
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: Row(children: [
          Image.asset('assets/icon.png',
              width: 40, height: 40, fit: BoxFit.contain),
          const SizedBox(width: 10),
          const Text('LLMLab',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [
                Color(0xFF2B5CFF),
                Color(0xFF7C5CFC),
              ]),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text('Google Colab',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          const Spacer(),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2456C8),
                foregroundColor: Colors.white),
            onPressed: () => showColabDialog(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Nuevo runtime'),
          ),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Colab — Entornos de ejecución',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
              'Gestiona y conecta tus runtimes de Google Colab desde LLMLab. '
              'Ejecuta código con GPU, monitorea recursos y revisa logs en '
              'tiempo real.'),
          const SizedBox(height: 16),
          panel([
            Row(children: [
              const Text('Runtime activo',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 10),
              Icon(Icons.circle, size: 10, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Text('Sin conexión',
                  style: TextStyle(color: cs.onSurfaceVariant)),
            ]),
            const SizedBox(height: 10),
            const Text('Runtime: GPU T4 · Google Colab',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              chipInfo(Icons.memory_rounded, 'GPU: NVIDIA T4 · 16 GB VRAM'),
              chipInfo(Icons.storage_rounded, 'RAM: 12 GB disponible'),
              chipInfo(Icons.schedule_rounded, 'Tiempo de sesión: —'),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              const Text('Estado: '),
              Chip(
                label: const Text('Desconectado'),
                visualDensity: VisualDensity.compact,
              ),
            ]),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: cs.surfaceContainerHigh,
                    foregroundColor: cs.onSurface),
                onPressed: () => showColabDialog(context),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reiniciar runtime'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                // Sin runtime conectado no hay nada que desconectar:
                // deshabilitado, pero con el rojo de la guía atenuado.
                onPressed: null,
                icon: const Icon(Icons.link_off_rounded),
                label: const Text('Desconectar'),
                style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    disabledForegroundColor:
                        Colors.redAccent.withValues(alpha: 0.55),
                    side: BorderSide(
                        color: Colors.redAccent.withValues(alpha: 0.55))),
              ),
            ),
          ]),
          const SizedBox(height: 20),
          const Text('Runtimes disponibles',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          panel([
            Row(children: [
              const Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Runtime: CPU · Sin GPU',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      Text('RAM: 12 GB · CPU: 2 vCPU',
                          style: TextStyle(fontSize: 12)),
                    ]),
              ),
              Icon(Icons.circle, size: 10, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              const Text('Desconectado'),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF4F8CFF),
                    side: const BorderSide(color: Color(0xFF4F8CFF))),
                onPressed: () => showColabDialog(context),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Conectar'),
              ),
            ]),
          ]),
          const SizedBox(height: 20),
          const Text('Consola de logs — runtime activo (GPU T4)',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: const SelectableText(
              'Sin runtime conectado. Tocá Conectar o Nuevo runtime para '
              'abrir el cliente Colab: sesiones, keep-alive, tareas y '
              'cuaderno de celdas.',
              style: TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text(
                  'Última actualización: — · Sin auto-refresh '
                  '(sin conexión)',
                  style: TextStyle(
                      fontSize: 12, color: cs.onSurfaceVariant)),
            ),
            Text('Logs en vivo',
                style:
                    TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            // Sin runtime conectado no hay logs en vivo que seguir.
            const Switch(value: false, onChanged: null),
          ]),
          if (scripts.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text('Scripts (.py)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            for (final e in scripts) tarjeta(e),
          ],
          if (cuadernos.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Cuadernos (.ipynb)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            for (final e in cuadernos) tarjeta(e),
          ],
        ]),
      ),
    ]);
  }
}
