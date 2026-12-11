# Hola mundo en Colab / Kaggle: inspecciona el entorno.
# Enviado desde lmmlab como kernel (script).
import os
import platform

print("Python:", platform.python_version())
print("SO:", platform.platform())
print("GPU:", os.popen("nvidia-smi -L 2>/dev/null").read() or "sin GPU")
print("Directorio:", os.getcwd())
print("Variables LLM_*:", sorted(k for k in os.environ if k.startswith("LLM_")))

# Siguiente paso: colab_traducir.ipynb traduce un dataset y deja
# dataset_es.jsonl listo para subirlo a Kaggle y correr kaggle_kernel.ipynb.
