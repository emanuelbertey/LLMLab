import 'package:flutter/material.dart';

/// Barra superior común a TODAS las secciones: a lo largo de toda la
/// ventana, altura fija 76, marca a la izquierda, pestañas de la
/// ventana centradas en el espacio libre y acciones a la derecha.
/// Igual en las 7 secciones, sin excepciones.
class BarraSuperiorSeccion extends StatelessWidget {
  /// Etiqueta de sección y nombres de pestañas: llegan YA traducidos
  /// por la pantalla llamante (con `t(...)`); acá solo va la marca.
  final String seccion;
  final List<(String, bool, VoidCallback?)> pestanas;
  final List<Widget> acciones;

  /// Extra junto al badge (p. ej. chip «demo (--dev)» de Colab).
  final Widget? extraIzquierda;

  const BarraSuperiorSeccion({
    super.key,
    required this.seccion,
    this.pestanas = const [],
    this.acciones = const [],
    this.extraIzquierda,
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
                    color: onTap == null && !sel
                        ? cs.onSurfaceVariant.withValues(alpha: 0.45)
                        : sel
                            ? cs.onSurface
                            : cs.onSurfaceVariant)),
          ),
        ),
      );
    }

    final badge = Container(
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
    );
    final marca = Row(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset('assets/icon.png',
            width: 44, height: 44, fit: BoxFit.contain),
      ),
      const SizedBox(width: 10),
      const Text('LLMLab',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(width: 14),
      badge,
      if (extraIzquierda != null) ...[
        const SizedBox(width: 10),
        extraIzquierda!,
      ],
    ]);
    final centro = Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (final p in pestanas) pill(p)],
    );
    final derecha = Row(mainAxisSize: MainAxisSize.min, children: acciones);

    return Container(
      height: 76,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(children: [
        marca,
        Expanded(child: Center(child: centro)),
        derecha,
      ]),
    );
  }
}
