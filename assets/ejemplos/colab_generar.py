# Genera textos con GPT-2 y los guarda como dataset sintético JSONL.
# Cambia PROMPTS por tus consignas. Salida: generado.jsonl.
import json
import os

PROMPTS = [
    "Había una vez, en un pueblo junto al mar,",
    "El zorro más viejo del bosque decidió un día",
    "Cuando llegaron a la estación abandonada, vieron",
]

from transformers import pipeline

gen = pipeline("text-generation", model="gpt2")

base = "/content" if os.path.isdir("/content") else "."
salida = os.path.join(base, "generado.jsonl")
with open(salida, "w", encoding="utf-8") as f:
    for prompt in PROMPTS:
        res = gen(prompt, max_new_tokens=120, num_return_sequences=1,
                  do_sample=True, temperature=0.9)
        texto = res[0]["generated_text"]
        fila = {
            "instruction": f"Escribe un texto sobre: {prompt}",
            "output": texto[len(prompt):].strip() or texto,
        }
        f.write(json.dumps(fila, ensure_ascii=False) + "\n")
        print("-", fila["output"][:80], "...")

print("filas:", len(PROMPTS), "| salida:", salida)
