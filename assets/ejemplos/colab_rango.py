# Bloque por rango: pide
# solo la ventana [BLOQUE*MB, (BLOQUE+1)*MB) del stream del dataset,
# salteando los bloques anteriores. No baja el dataset entero.
# Salida: rango_<bloque>.txt en /content (Colab) o en el directorio actual.
import os

from datasets import load_dataset

DATASET = "wikimedia/wikipedia"
CONFIG = "20231101.es"  # vacío = sin config
SPLIT = "train"
BLOQUE = 0
MB_POR_BLOQUE = 3.0

objetivo = int(MB_POR_BLOQUE * 1024 * 1024)
a_saltar = BLOQUE * objetivo

kwargs = {"split": SPLIT, "streaming": True}
if CONFIG:
    ds = load_dataset(DATASET, CONFIG, **kwargs)
else:
    ds = load_dataset(DATASET, **kwargs)


def texto_fila(item):
    # Con título: --- título --- + texto + doble salto. Genérico: campo text.
    if isinstance(item, dict) and "title" in item and "text" in item:
        return f"--- {item['title']} ---\n{item['text']}\n\n"
    if isinstance(item, dict) and item.get("text"):
        return f"{item['text']}\n\n"
    return f"{item}\n\n"


it = iter(ds)
saltados = 0
if a_saltar:
    print(f"salteando {a_saltar // 2**20}MB ({BLOQUE} bloques)...")
while saltados < a_saltar:
    try:
        item = next(it)
    except StopIteration:
        print("stream agotado salteando")
        break
    saltados += len(texto_fila(item).encode("utf-8"))

base = "/content" if os.path.isdir("/content") else "."
salida = os.path.join(base, f"rango_{BLOQUE}.txt")
escritos = 0
articulos = 0
with open(salida, "w", encoding="utf-8") as f:
    for item in it:
        texto = texto_fila(item)
        tam = len(texto.encode("utf-8"))
        if tam > objetivo:
            print(f"  salteando artículo enorme de {tam} bytes")
            continue
        if escritos + tam > objetivo:
            break
        f.write(texto)
        escritos += tam
        articulos += 1

print(f"bloque {BLOQUE}: {articulos} filas · {escritos} bytes")
print("salida:", salida)
