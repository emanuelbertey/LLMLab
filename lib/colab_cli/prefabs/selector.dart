import 'package:flutter/material.dart';

import 'catalogo.dart';
import 'prefab_colab.dart';

/// Diálogo para elegir una plantilla. Devuelve null si se cancela.
Future<PrefabColab?> elegirPrefab(BuildContext context) {
  return showDialog<PrefabColab>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Plantillas'),
      content: SizedBox(
        width: 520,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final p in prefabsColab)
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: Text(p.nombre),
                subtitle: Text(p.descripcion),
                trailing: p.pideArgumento
                    ? const Icon(Icons.edit_note_rounded)
                    : null,
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
      ],
    ),
  );
}
