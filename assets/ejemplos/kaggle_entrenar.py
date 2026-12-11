# Entrena un clasificador simple en Kaggle (sklearn ya viene instalado).
# Entrada: un CSV o JSONL de /kaggle/input (por ejemplo el dataset_es.jsonl
# que genera colab_traducir.ipynb y se sube como dataset).
# Salida: /kaggle/working/modelo.pkl
import glob
import os
import pickle

import pandas as pd
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.model_selection import train_test_split


def cargar():
    rutas = (glob.glob("/kaggle/input/**/*.jsonl", recursive=True)
             + glob.glob("/kaggle/input/**/*.csv", recursive=True))
    if not rutas:
        print("Sin dataset de entrada: uso texto de juguete.")
        return pd.DataFrame({"output": ["hola mundo", "adiós", "buen día"]})
    ruta = rutas[0]
    print("Leyendo", ruta)
    if ruta.endswith(".jsonl"):
        return pd.read_json(ruta, lines=True)
    return pd.read_csv(ruta)


df = cargar()
columna = "output" if "output" in df.columns else df.columns[0]
textos = df[columna].astype(str).tolist()
etiquetas = [len(t) % 2 for t in textos]  # etiqueta de juguete por largo

X_train, X_test, y_train, y_test = train_test_split(
    textos, etiquetas, test_size=0.3, random_state=0)
vec = TfidfVectorizer(max_features=2000)
modelo = LogisticRegression(max_iter=500).fit(vec.fit_transform(X_train), y_train)
print("exactitud:", modelo.score(vec.transform(X_test), y_test))

salida = "/kaggle/working" if os.path.isdir("/kaggle") else "."
with open(os.path.join(salida, "modelo.pkl"), "wb") as f:
    pickle.dump((vec, modelo), f)
print("guardado", os.path.join(salida, "modelo.pkl"))
