# Traduce el campo output de un JSONL sin API key, con un modelo
# MarianMT bajado de Hugging Face (Helsinki-NLP/opus-mt-en-es).
# Entrada: /content/dataset.jsonl si existe; si no, filas de ejemplo.
# Salida: dataset_es.jsonl al lado de la entrada.
import json
import os

RUTA = "/content/dataset.jsonl" if os.path.exists("/content/dataset.jsonl") else None

if RUTA:
    with open(RUTA, encoding="utf-8") as f:
        filas = [json.loads(l) for l in f if l.strip()]
else:
    print("sin /content/dataset.jsonl: uso filas de ejemplo")
    filas = [
        {"instruction": "Say hello", "output": "Hello, how are you today?"},
        {"instruction": "Say goodbye", "output": "See you tomorrow morning."},
    ]

from transformers import pipeline

traductor = pipeline("translation", model="Helsinki-NLP/opus-mt-en-es")

salida = os.path.join(os.path.dirname(RUTA) if RUTA else "/content" if os.path.isdir("/content") else ".",
                      "dataset_es.jsonl")
con = 0
with open(salida, "w", encoding="utf-8") as f:
    for fila in filas:
        texto = str(fila.get("output") or fila.get("response") or "").strip()
        if texto:
            fila = dict(fila)
            fila["output"] = traductor(texto)[0]["translation_text"]
            con += 1
        f.write(json.dumps(fila, ensure_ascii=False) + "\n")

print(f"traducidas: {con} de {len(filas)}")
print("salida:", salida)
