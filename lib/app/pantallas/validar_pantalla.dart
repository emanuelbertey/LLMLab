import 'package:flutter/material.dart';

import '../../dataset/modelo.dart';
import '../../dataset/repositorio.dart';
import '../../validate/validador.dart';
import '../widgets/barra_superior.dart';
import '../widgets/comunes.dart';

/// Validar según guia_validar: título grande, tarjetas de resumen,
/// chequeos del dataset y estadísticas. Todos los números salen del
/// [ResumenValidacion] real; sin validar se muestran guiones, no
/// ejemplos. "Contaminación" se mide contra un archivo de datos de
/// prueba que elige el usuario (coincidencia exacta normalizada);
/// sin ese archivo la tarjeta muestra guión, no un 0% inventado. La
/// regla "Sin lenguaje ofensivo" se mide por lista de términos
/// (ver ValidadorDataset).
class ValidarPantalla extends StatefulWidget {
  /// En escritorio las pestanas/acciones de la ventana van en la
  /// barra superior a lo largo (ver [ValidarPantallaState.encabezado]).
  final bool encabezadoExterno;
  const ValidarPantalla({super.key, this.encabezadoExterno = false});

  @override
  State<ValidarPantalla> createState() => ValidarPantallaState();
}

class ValidarPantallaState extends State<ValidarPantalla> {
  final cambios = ValueNotifier<int>(0);
  final _scroll = ScrollController();
  int _pestana = 0;

  void _irA(int i, double offset) {
    setState(() => _pestana = i);
    cambios.value++;
    if (_scroll.hasClients) {
      _scroll.animateTo(
          offset.clamp(0, _scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut);
    }
  }

  Widget encabezado(BuildContext context) => BarraSuperiorSeccion(
        seccion: 'Validar',
        pestanas: [
          ('Validar', _pestana == 0, () => _irA(0, 0)),
          ('Chequeos', _pestana == 1, () => _irA(1, 420)),
          ('Estadísticas', _pestana == 2, () => _irA(2, 950)),
        ],
        acciones: [
          const SizedBox(width: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2456C8),
                foregroundColor: Colors.white),
            onPressed: _validar,
            icon: const Icon(Icons.fact_check_rounded),
            label: const Text('Elegir JSONL y validar'),
          ),
        ],
      );

  static const _verde = Color(0xFF3FA46A);
  static const _rojo = Color(0xFFE05252);
  static const _idiomas = {
    'es': 'español',
    'en': 'inglés',
    'pt': 'portugués',
    'fr': 'francés',
    'de': 'alemán',
  };

  String _idioma = 'es';
  ResumenValidacion? _resumen;
  String _estado = 'Abrí un JSONL para validarlo';
  Duration? _duracion;
  List<FilaDataset>? _filas;
  String? _nombre;
  List<FilaDataset>? _prueba;
  String? _nombrePrueba;

  Future<void> _validar() async {
    final r = await elegirJsonl();
    if (r == null) return;
    setState(() => _estado = 'Validando…');
    _filas = await RepositorioDataset.leer(r);
    _nombre = nombreBase(r);
    _correr();
  }

  /// Datos de prueba contra los que medir contaminación; si ya había
  /// un dataset validado, se vuelve a correr con la comparación.
  Future<void> _elegirPrueba() async {
    final r = await elegirJsonl();
    if (r == null) return;
    _prueba = await RepositorioDataset.leer(r);
    _nombrePrueba = nombreBase(r);
    if (_filas != null) {
      _correr();
    } else {
      setState(() => _estado =
          'Datos de prueba: $_nombrePrueba · ${_prueba!.length} filas. '
              'Ahora elegí el JSONL a validar');
    }
  }

  void _correr() {
    final filas = _filas!;
    final reloj = Stopwatch()..start();
    final resumen = ValidadorDataset.validar(filas,
        idiomaEsperado: _idioma, datosPrueba: _prueba);
    reloj.stop();
    if (!mounted) return;
    setState(() {
      _resumen = resumen;
      _duracion = reloj.elapsed;
      _estado = '$_nombre · ${filas.length} filas · '
          '${resumen.errores} errores · ${resumen.avisos} avisos'
          '${_nombrePrueba == null ? '' : ' · prueba: $_nombrePrueba'}';
    });
  }

  List<Incidencia> _de(ResumenValidacion r, bool Function(Incidencia) f) =>
      r.incidencias.where(f).toList();

  @override
  Widget build(BuildContext context) {
    final r = _resumen;
    final cs = Theme.of(context).colorScheme;
    return ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
        children: [
          const Text('Validar',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
              'Comprueba la calidad y consistencia del dataset antes del '
              'entrenamiento',
              style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
          const SizedBox(height: 16),
          Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Idioma esperado: '),
                  DropdownButton<String>(
                    value: _idioma,
                    items: [
                      for (final e in _idiomas.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() => _idioma = v ?? 'es'),
                  ),
                ]),
                FilledButton.icon(
                  onPressed: _validar,
                  icon: const Icon(Icons.fact_check_rounded),
                  label: const Text('Elegir JSONL y validar'),
                ),
                OutlinedButton.icon(
                  onPressed: _elegirPrueba,
                  icon: const Icon(Icons.science_outlined),
                  label: Text(_nombrePrueba == null
                      ? 'Datos de prueba (opcional)'
                      : 'Prueba: $_nombrePrueba'),
                ),
                Text(_estado,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ]),
          const SizedBox(height: 20),
          _tarjetas(context, r),
          const SizedBox(height: 28),
          const Text('Chequeos del dataset',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          Text('Resultados del análisis automático',
              style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (r == null)
            _vacio(
                context, 'Todavía no hay chequeos: elegí un JSONL y validalo.')
          else
            ..._chequeos(context, r),
          const SizedBox(height: 28),
          const Text('Estadísticas',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          Text('Métricas del dataset validado',
              style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (r == null)
            _vacio(context, 'Sin estadísticas hasta validar un dataset.')
          else ...[
            _estadisticas(context, r),
            const SizedBox(height: 16),
            _recomendacion(context, r),
            if (r.incidencias.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                  'Incidencias (${r.incidencias.length}'
                  '${r.incidencias.length > 100 ? ', primeras 100' : ''})',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final i in r.incidencias.take(100))
                ListTile(
                  dense: true,
                  leading: Icon(
                    i.severidad == Severidad.error
                        ? Icons.error_rounded
                        : Icons.warning_amber_rounded,
                    size: 18,
                    color:
                        i.severidad == Severidad.error ? _rojo : Colors.orange,
                  ),
                  title: Text('Fila ${i.fila}: ${i.mensaje}',
                      style: const TextStyle(fontSize: 12)),
                ),
            ],
          ],
        ]);
  }

  Widget _vacio(BuildContext context, String texto) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(texto, style: TextStyle(color: cs.onSurfaceVariant)),
    );
  }

  Widget _tarjetas(BuildContext context, ResumenValidacion? r) {
    final filasConError = r == null
        ? 0
        : _de(r, (i) => i.severidad == Severidad.error)
            .map((i) => i.fila)
            .toSet()
            .length;
    final validas = r == null ? 0 : r.total - filasConError;
    final dups = r == null
        ? <Incidencia>[]
        : _de(r, (i) => i.mensaje.startsWith('Duplicada'));
    final contaminadas = r?.contaminadas;
    String pct(int n, int total) =>
        total == 0 ? '—' : '${(100 * n / total).toStringAsFixed(1)}%';

    final tarjetas = [
      _tarjeta(
        context,
        ok: r == null ? null : filasConError == 0,
        titulo: 'Filas válidas',
        valor: r == null ? '—' : '$validas / ${r.total}',
        detalle: r == null
            ? 'Sin validar todavía'
            : '✓ ${pct(validas, r.total)} válidas',
        detalleOk: true,
      ),
      _tarjeta(
        context,
        ok: r == null ? null : dups.isEmpty,
        titulo: 'Duplicados',
        valor: r == null
            ? '—'
            : dups.isEmpty
                ? '0 detectados'
                : '${dups.length} detectados',
        detalle: r == null
            ? 'Sin validar todavía'
            : dups.isEmpty
                ? '✓ Sin duplicados exactos'
                : '✕ Revisar filas ${dups.take(4).map((i) => i.fila).join(', ')}'
                    '${dups.length > 4 ? '…' : ''}',
        detalleOk: dups.isEmpty,
      ),
      _tarjeta(
        context,
        ok: contaminadas?.isEmpty,
        titulo: 'Contaminación',
        valor: contaminadas == null ? '—' : pct(contaminadas.length, r!.total),
        detalle: r == null
            ? 'Sin validar todavía'
            : contaminadas == null
                ? 'Sin datos de prueba: elegí un archivo para comparar'
                : contaminadas.isEmpty
                    ? '✓ Sin contaminación detectada '
                        '(${r.totalPrueba} filas de prueba)'
                    : '✕ ${contaminadas.length} filas coinciden con '
                        'los datos de prueba',
        detalleOk: contaminadas != null && contaminadas.isEmpty,
      ),
    ];
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 720) {
        return Column(children: [
          for (final t in tarjetas) ...[t, const SizedBox(height: 12)],
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < tarjetas.length; i++) ...[
          if (i > 0) const SizedBox(width: 16),
          Expanded(child: tarjetas[i]),
        ],
      ]);
    });
  }

  Widget _tarjeta(BuildContext context,
      {required bool? ok,
      required String titulo,
      required String valor,
      required String detalle,
      required bool detalleOk}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(
          child: CircleAvatar(
            radius: 26,
            backgroundColor:
                ok == null ? cs.surfaceContainerHighest : (ok ? _verde : _rojo),
            child: Icon(
              ok == null
                  ? Icons.remove_rounded
                  : ok
                      ? Icons.check_rounded
                      : Icons.priority_high_rounded,
              color: ok == null ? cs.onSurfaceVariant : Colors.white,
              size: 30,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(titulo,
            style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
        const SizedBox(height: 4),
        Text(valor,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(detalle,
            style: TextStyle(
                fontSize: 13,
                color: ok == null
                    ? cs.onSurfaceVariant
                    : detalleOk
                        ? _verde
                        : _rojo)),
      ]),
    );
  }

  List<Widget> _chequeos(BuildContext context, ResumenValidacion r) {
    final salidaVacia = _de(r, (i) => i.mensaje == 'Salida vacía');
    final instruccionVacia = _de(r, (i) => i.mensaje == 'Instrucción vacía');
    final dups = _de(r, (i) => i.mensaje.startsWith('Duplicada'));
    final idiomaMal = _de(r, (i) => i.mensaje.startsWith('Idioma detectado'));
    final largoMal = _de(r, (i) => i.mensaje.startsWith('Texto muy'));
    final ofensivo =
        _de(r, (i) => i.mensaje.startsWith('Posible lenguaje ofensivo'));

    String filas(List<Incidencia> xs) =>
        '→ Filas ${xs.take(4).map((i) => i.fila).join(', ')}'
        '${xs.length > 4 ? '…' : ''}';

    final contaminadas = r.contaminadas;
    final filasChequeo = <(bool?, String, String?, String)>[
      (
        salidaVacia.isEmpty,
        'Formato de respuesta válido',
        salidaVacia.isEmpty ? null : filas(salidaVacia),
        salidaVacia.isEmpty
            ? '✓ ${r.total} / ${r.total} correctas'
            : '✕ ${salidaVacia.length} con salida vacía',
      ),
      (
        instruccionVacia.isEmpty,
        'Esquema de datos coherente',
        instruccionVacia.isEmpty ? null : filas(instruccionVacia),
        instruccionVacia.isEmpty
            ? '✓ Todos los campos cumplen el esquema'
            : '✕ ${instruccionVacia.length} sin instrucción',
      ),
      (
        dups.isEmpty,
        dups.isEmpty ? 'Sin duplicados' : 'Duplicados detectados',
        dups.isEmpty ? null : filas(dups),
        dups.isEmpty
            ? '✓ Sin duplicados exactos'
            : '✕ ${dups.length} duplicados exactos encontrados',
      ),
      (
        contaminadas?.isEmpty,
        'Sin contaminación externa',
        contaminadas == null || contaminadas.isEmpty
            ? null
            : '→ Filas ${contaminadas.take(4).join(', ')}'
                '${contaminadas.length > 4 ? '…' : ''} están en los '
                'datos de prueba',
        contaminadas == null
            ? '— Sin datos de prueba para comparar'
            : contaminadas.isEmpty
                ? '✓ 0% coincidencia con datos de prueba'
                : '✕ ${r.total == 0 ? 0 : (100 * contaminadas.length / r.total).toStringAsFixed(1)}% '
                    'coincidencia con datos de prueba',
      ),
      (
        idiomaMal.isEmpty,
        'Idioma esperado: ${_idiomas[_idioma]}',
        idiomaMal.isEmpty ? null : filas(idiomaMal),
        idiomaMal.isEmpty
            ? '✓ Todas en ${_idiomas[_idioma]} (o sin detectar)'
            : '✕ ${idiomaMal.length} en otro idioma',
      ),
      (
        largoMal.isEmpty,
        'Largo de texto',
        largoMal.isEmpty ? null : filas(largoMal),
        largoMal.isEmpty
            ? '✓ Sin textos fuera de rango'
            : '✕ ${largoMal.length} fuera de rango',
      ),
      (
        ofensivo.isEmpty,
        'Regla: Sin lenguaje ofensivo',
        ofensivo.isEmpty
            ? null
            : '→ ${ofensivo.length == 1 ? 'Fila ${ofensivo.first.fila} contiene' : 'Filas ${ofensivo.take(4).map((i) => i.fila).join(', ')}${ofensivo.length > 4 ? '…' : ''} contienen'} '
                'posible lenguaje inapropiado',
        ofensivo.isEmpty
            ? '✓ Sin términos ofensivos de la lista'
            : '✕ ${ofensivo.length} '
                '${ofensivo.length == 1 ? 'infracción encontrada' : 'infracciones encontradas'}',
      ),
    ];

    return [
      for (final (ok, titulo, sub, detalle) in filasChequeo) ...[
        _chequeo(context, ok, titulo, sub, detalle),
        const SizedBox(height: 10),
      ],
    ];
  }

  Widget _chequeo(BuildContext context, bool? ok, String titulo, String? sub,
      String detalle) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        CircleAvatar(
          radius: 20,
          backgroundColor:
              ok == null ? cs.surfaceContainerHighest : (ok ? _verde : _rojo),
          child: Icon(
              ok == null
                  ? Icons.remove_rounded
                  : ok
                      ? Icons.check_rounded
                      : Icons.priority_high_rounded,
              color: ok == null ? cs.onSurfaceVariant : Colors.white,
              size: 24),
        ),
        const SizedBox(width: 16),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (sub != null)
              Text(sub,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          ]),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(detalle,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 14,
                  color: ok == null
                      ? cs.onSurfaceVariant
                      : ok
                          ? _verde
                          : _rojo)),
        ),
      ]),
    );
  }

  Widget _estadisticas(BuildContext context, ResumenValidacion r) {
    final cs = Theme.of(context).colorScheme;
    final idiomas = r.idiomas.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final segundos = (_duracion?.inMilliseconds ?? 0) / 1000;
    final por100 = r.total == 0 ? 0.0 : segundos * 100 / r.total;

    Widget caja(String titulo, List<Widget> hijos) => Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            ...hijos,
          ]),
        );

    final distribucion = caja('Distribución de idiomas', [
      for (final e in idiomas) ...[
        Row(children: [
          SizedBox(
              width: 90,
              child: Text(_idiomas[e.key] ?? e.key,
                  style: const TextStyle(fontSize: 14))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: r.total == 0 ? 0 : e.value / r.total,
                minHeight: 18,
                backgroundColor: cs.surfaceContainerHighest,
                color: e.key == _idioma
                    ? const Color(0xFF4C8DFF)
                    : cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
              '${e.value} (${r.total == 0 ? 0 : (100 * e.value / r.total).round()}%)',
              style: const TextStyle(fontSize: 14)),
        ]),
        const SizedBox(height: 10),
      ],
    ]);

    final tiempo = caja('Tiempo de procesamiento', [
      Text('${segundos.toStringAsFixed(1)}s',
          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text('Promedio por 100 filas: ${por100.toStringAsFixed(2)}s',
          style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
      const SizedBox(height: 4),
      Text('${r.total} filas · ${r.errores} errores · ${r.avisos} avisos',
          style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
    ]);

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 720) {
        return Column(children: [
          distribucion,
          const SizedBox(height: 12),
          tiempo,
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: distribucion),
        const SizedBox(width: 16),
        Expanded(child: tiempo),
      ]);
    });
  }

  Widget _recomendacion(BuildContext context, ResumenValidacion r) {
    final cs = Theme.of(context).colorScheme;
    final dups = _de(r, (i) => i.mensaje.startsWith('Duplicada')).length;
    final ofensivo =
        _de(r, (i) => i.mensaje.startsWith('Posible lenguaje ofensivo')).length;
    final contaminadas = r.contaminadas?.length ?? 0;
    final texto = r.errores > 0
        ? 'Recomendación: corregir las ${r.errores} filas con error antes de '
            'continuar al entrenamiento'
        : contaminadas > 0
            ? 'Recomendación: quitar las $contaminadas filas que coinciden '
                'con los datos de prueba antes de entrenar'
            : dups > 0
                ? 'Recomendación: revisar y eliminar los $dups duplicados antes '
                    'de continuar al entrenamiento'
                : ofensivo > 0
                    ? 'Recomendación: revisar las $ofensivo filas con posible '
                        'lenguaje ofensivo antes de continuar al entrenamiento'
                    : r.avisos > 0
                        ? 'Recomendación: revisar los ${r.avisos} avisos antes de '
                            'continuar al entrenamiento'
                        : 'Sin incidencias: el dataset está listo para entrenar';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF4C8DFF).withValues(alpha: 0.10),
        border:
            Border.all(color: const Color(0xFF4C8DFF).withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(Icons.info_outline_rounded, color: cs.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(texto, style: const TextStyle(fontSize: 14))),
      ]),
    );
  }
}
