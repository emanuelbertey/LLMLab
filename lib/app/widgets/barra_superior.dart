import 'package:flutter/material.dart';

/// Barra superior a lo largo de toda la ventana, igual en todas las
/// secciones: icono + LLMLab + badge de la sección a la izquierda,
/// pestañas/acciones de la ventana a la derecha. Altura fija 76.
class BarraSuperiorSeccion extends StatelessWidget {
  final String seccion;
  final List<(String, bool, VoidCallback?)> pestanas;
  final List<Widget> acciones;
  const BarraSuperiorSeccion({
    super.key,
    required this.seccion,
    this.pestanas = const [],
    this.acciones = const [],
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget pill((String, bool, VoidCallback?) p) {
      final (nombre, sel, onTap) = p;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color:
                  sel ? cs.surfaceContainerLowest : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
              border: Border(
                  bottom: BorderSide(
                      color: sel ? const Color(0xFF2F6BFF) : Colors.transparent,
                      width: 3)),
            ),
            child: Text(nombre,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: sel ? cs.onSurface : cs.onSurfaceVariant)),
          ),
        ),
      );
    }

    return Container(
      height: 76,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset('assets/icon.png',
              width: 44, height: 44, fit: BoxFit.contain),
        ),
        const SizedBox(width: 10),
        const Text('LLMLab',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(width: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [
              Color(0xFF2B5CFF),
              Color(0xFF7C5CFC),
            ]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(seccion,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [for (final p in pestanas) pill(p)],
          ),
        ),
        ...acciones,
      ]),
    );
  }
}
