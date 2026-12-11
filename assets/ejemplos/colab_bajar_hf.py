# Baja un archivo de un dataset de Hugging Face a este entorno.
# Cambia DATASET_ID y ARCHIVO por el dataset que quieras.
# Salida: el archivo en /content (Colab) o en el directorio actual.
import os
import urllib.request

DATASET_ID = "HuggingFaceH4/ultrachat_200k"
ARCHIVO = "train_sft.jsonl.gz"

base = "/content" if os.path.isdir("/content") else "."
os.makedirs(base, exist_ok=True)
salida = os.path.join(base, ARCHIVO)

try:
    from huggingface_hub import hf_hub_download

    ruta = hf_hub_download(
        repo_id=DATASET_ID, filename=ARCHIVO, repo_type="dataset", local_dir=base
    )
    print("bajado con hf_hub_download:", ruta)
except Exception as e:
    url = f"https://huggingface.co/datasets/{DATASET_ID}/resolve/main/{ARCHIVO}"
    print("fallback urllib:", url, f"({e})")
    urllib.request.urlretrieve(url, salida)
    print("bajado:", salida)

print("archivo:", salida, "| tamaño:", os.path.getsize(salida), "bytes")
