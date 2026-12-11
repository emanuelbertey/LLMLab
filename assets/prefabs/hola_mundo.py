# Prefab mínimo: probar el runtime de Colab/Kaggle.
import os
import platform

print("Hola desde el kernel")
print("Python:", platform.python_version())
print("SO:", platform.platform())
print("GPU:", os.popen("nvidia-smi -L 2>/dev/null").read() or "sin GPU")
print("Directorio:", os.getcwd())
