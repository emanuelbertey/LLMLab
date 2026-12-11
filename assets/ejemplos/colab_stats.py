# Estadísticas rápidas de un JSONL: filas, campos y largos de textos.
# Entrada: /content/dataset.jsonl si existe, o ./dataset.jsonl.
import json
import os
import statistics

RUTA = "/content/dataset.jsonl" if os.path.exists("/content/dataset.jsonl") else "dataset.jsonl"


def campo(fila, *claves):
    for c in claves:
        v = fila.get(c)
        if v:
            return str(v)
    return ""


filas = []
with open(RUTA, encoding="utf-8") as f:
    for linea in f:
        if linea.strip():
            filas.append(json.loads(linea))


def resumen(nombre, textos):
    largos = [len(t) for t in textos]
    palabras = [len(t.split()) for t in textos]
    if not largos:
        print(f"{nombre}: sin datos")
        return
    print(f"{nombre}: n={len(largos)}")
    print(f"  caracteres: min={min(largos)} prom={statistics.mean(largos):.1f} "
          f"med={statistics.median(largos):.0f} max={max(largos)}")
    print(f"  palabras:   min={min(palabras)} prom={statistics.mean(palabras):.1f} "
          f"med={statistics.median(palabras):.0f} max={max(palabras)}")


print("archivo:", RUTA, "| filas:", len(filas))
resumen("instruction", [campo(f, "instruction", "instruccion") for f in filas])
resumen("output", [campo(f, "output", "response", "salida") for f in filas])
vacias = sum(1 for f in filas
             if not campo(f, "instruction", "instruccion").strip()
             and not campo(f, "output", "response", "salida").strip())
print("filas vacías:", vacias)
