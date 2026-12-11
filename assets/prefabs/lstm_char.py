# Entrena un modelo char-level (CNN + LSTM) y genera texto.
#
# Argumento (una línea por campo, opcional):
#   1. texto de entrenamiento
#   2. épocas (default 30)
#   3. caracteres a generar (default 200)
import torch
import torch.nn as nn

lineas = [l for l in ARG.strip().splitlines() if l.strip()] if "ARG" in dir() else []
texto = lineas[0] if lineas else "hola mundo, esto es un ejemplo char level. "
epocas = int(lineas[1]) if len(lineas) > 1 else 30
generar_n = int(lineas[2]) if len(lineas) > 2 else 200
if len(texto) < 40:
    texto = (texto + " ") * (40 // max(1, len(texto)) + 1)

chars = sorted(set(texto))
stoi = {c: i for i, c in enumerate(chars)}
itos = {i: c for c, i in stoi.items()}
datos = torch.tensor([stoi[c] for c in texto], dtype=torch.long)

SEQ = 24


def lotes(n=16):
    for _ in range(n):
        i = torch.randint(0, len(datos) - SEQ - 1, (1,)).item()
        yield datos[i:i + SEQ], datos[i + 1:i + SEQ + 1]


class Modelo(nn.Module):
    def __init__(self, vocab, emb=32, canales=64, oculto=128):
        super().__init__()
        self.emb = nn.Embedding(vocab, emb)
        self.conv = nn.Conv1d(emb, canales, kernel_size=3, padding=1)
        self.lstm = nn.LSTM(canales, oculto, batch_first=True)
        self.fc = nn.Linear(oculto, vocab)

    def forward(self, x):
        x = self.emb(x).transpose(1, 2)                 # (B, emb, T)
        x = torch.relu(self.conv(x)).transpose(1, 2)   # (B, T, canales)
        x, _ = self.lstm(x)
        return self.fc(x)


equipo = "cuda" if torch.cuda.is_available() else "cpu"
modelo = Modelo(len(chars)).to(equipo)
opt = torch.optim.Adam(modelo.parameters(), lr=3e-3)
perdida = nn.CrossEntropyLoss()

for epoca in range(epocas):
    total = 0.0
    for x, y in lotes():
        x, y = x.to(equipo), y.to(equipo)
        opt.zero_grad()
        salida = modelo(x)
        l = perdida(salida.reshape(-1, len(chars)), y.reshape(-1))
        l.backward()
        opt.step()
        total += l.item()
    if epoca == 0 or (epoca + 1) % 5 == 0:
        print(f"epoca {epoca + 1}/{epocas} perdida {total / 16:.4f}")


@torch.no_grad()
def generar(inicio, n):
    modelo.eval()
    out = inicio
    x = torch.tensor([[stoi[c] for c in inicio if c in stoi]],
                     device=equipo)
    if x.numel() == 0:
        x = torch.tensor([[0]], device=equipo)
    for _ in range(n):
        y = modelo(x[:, -SEQ:])[0, -1]
        i = torch.multinomial(torch.softmax(y, dim=-1), 1).item()
        out += itos[i]
        x = torch.cat([x, torch.tensor([[i]], device=equipo)], dim=1)
    return out


print("\n--- generado ---")
print(generar(texto[0], generar_n))
