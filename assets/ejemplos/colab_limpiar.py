# Limpia un JSONL: quita filas vacías (sin instrucción ni salida) y
# duplicadas exactas. No pisa la entrada: deja <nombre>_limpio.jsonl.
import json
import os

RUTA = "/content/dataset.jsonl" if os.path.exists("/content/dataset.jsonl") else "dataset.jsonl"


def campo(fila, *claves):
    for c in claves:
        v = fila.get(c)
        if v:
            return str(v)
    return ""


seen = set()
limpias = []
vacias = dup = 0
with open(RUTA, encoding="utf-8") as f:
    for linea in f:
        if not linea.strip():
            continue
        fila = json.loads(linea)
        instr = campo(fila, "instruction", "instruccion")
        salida = campo(fila, "output", "response", "salida")
        if not instr.strip() and not salida.strip():
            vacias += 1
            continue
        clave = (instr, salida)
        if clave in seen:
            dup += 1
            continue
        seen.add(clave)
        limpias.append(fila)

salida = os.path.join(os.path.dirname(RUTA) or ".", "dataset_limpio.jsonl")
with open(salida, "w", encoding="utf-8") as f:
    for fila in limpias:
        f.write(json.dumps(fila, ensure_ascii=False) + "\n")

print(f"entrada: {RUTA}")
print(f"quedan: {len(limpias)} | vacías: {vacias} | duplicadas: {dup}")
print("salida:", salida)
