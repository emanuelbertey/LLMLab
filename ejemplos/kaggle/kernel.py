import os, platform
print("hola desde Kaggle", platform.python_version())
print("GPU:", os.popen("nvidia-smi -L 2>/dev/null").read() or "sin GPU")
