<p align="center">
  <img src="capture/icon.png" alt="lmmlab" width="180">
</p>

<h1 align="center">lmmlab</h1>

Laboratorio de datasets en **Flutter + Rust**: descarga datasets desde
Hugging Face, los traduce a otro idioma con modelos free por API key,
genera datos sintéticos (cuentos/historias), filtra contaminación y
valida, además de un **cliente Colab** nativo en Dart

Corre en **Android, Windows y Linux** (notificaciones del sistema en los
tres).

## Capturas

<p align="center">
  <img src="capture/iconos_datasets_centradas.png" alt="Datasets" width="900">
  <br>
  <sub>Datasets: barra superior con etiqueta azul a la izquierda y pestañas
  centradas (igual en las 7 secciones), iconos de la barra izquierda,
  búsqueda HF y rango de filas con split train/test.</sub>
</p>

<p align="center">
  <img src="capture/crear_pedido_exacto.png" alt="Generar" width="900">
  <br>
  <sub>Generar: pedido exacto que se envía al modelo, derivado de la misma
  instrucción que queda en la fila; las filas se acumulan entre corridas.</sub>
</p>

<p align="center">
  <img src="capture/python_candado_json.png" alt="Colab Python" width="900">
  <br>
  <sub>Colab Python: candado PIN (solo RAM) y cuaderno de celdas
  guardar/abrir en JSON.</sub>
</p>

<p align="center">
  <img src="capture/tareas_bloqueado.png" alt="Tareas Colab bloqueado" width="900">
  <br>
  <sub>Tareas Colab bloqueado con PIN: no se edita ni cancela sin querer.</sub>
</p>

<p align="center">
  <img src="capture/colab.png" alt="Cliente Colab" width="466">
  <br>
  <sub>Cliente Colab: sesiones, tareas y cuaderno de celdas.</sub>
</p>

<p align="center">
  <img src="capture/kaggle.png" alt="Kaggle" width="620">
  <br>
  <sub>Kaggle: subir/bajar datasets y modelos, y enviar kernels (script o cuaderno).</sub>
</p>

## Módulos

```
lib/
├─ app/                 shell, pantallas y ajustes de API
│  ├─ app.dart          NavigationRail (escritorio) / NavigationBar (Android)
│  ├─ ajustes_api.dart  endpoint/modelo/apiKey/hfToken
│  ├─ pantallas/        datasets, traducir, generar, validar, colab, ajustes
│  └─ widgets/          elegir archivos, rutas, sufijos
├─ core/notificaciones/ contrato común + Android/Linux y Windows
├─ dataset/             modelo común, repositorio JSONL, filtro, generador
├─ translate/           proveedor OpenAI-compatible, prompts, traductor
├─ validate/            detector de idioma heurístico + validador
├─ colab_cli/           cliente Colab  (13 archivos)
├─ kaggle/              cliente Kaggle: subir/bajar dataset y modelo (acepta la cuenta por parámetro)
└─ services/            adaptadores que usa colab_cli (settings, db, crypto…)

rust/src/api/
├─ hf.rs                HF Hub oficial (hf-hub): descarga y caché
├─ dataset.rs           JSONL, contaminación por n-gramas, stats, historias
└─ subida.rs            subida a HF por la API de commits
```

## Flujo de trabajo

1. **Datasets**: abrir un JSONL (Alpaca/Dolly u otro), ver estadísticas,
   quitar vacías/duplicadas y filtrar contaminación contra un corpus.
2. **Traducir**: elegir JSONL, traducir por tandas con checkpoint (si se
   corta, reanuda sin repetir) y validar N muestras por retrotraducción.
3. **Generar**: datos sintéticos por plantillas o con el modelo. Crear es
   global (cantidad, usar API y selector de endpoint/modelo); sin prompt
   escondido: el pedido sale de la instrucción+entrada de la fila y se ve
   antes de generar; las filas se acumulan en Vista previa.
4. **Validar**: idioma esperado, campos vacíos, largos, duplicados.
5. **Colab**: cliente nativo en `lib/colab_cli`, estado compartido entre
   pestaña y sesiones, contador de pings con Log, candado PIN solo RAM en
   Tareas y celdas, cuaderno JSON guardar/abrir. Demo sin cuenta solo con
   `--dev` (Windows/Linux).
6. **Kaggle**: cuota legible, tabs Resumen/Kernel/Archivos y descarga por
   rangos HTTP (bloques con Range, reanudable).
7. **Ajustes**: una tarjeta por proveedor (una key, varios modelos),
   Kaggle usuario+API, Colab secret/token, token de HF y tema; cada
   Guardar avisa si guardó.

El script de referencia en Python (`traducir_dataset.py`) define el
comportamiento del pipeline; la implementación está en Dart.

## Compilar

Dos fases por workflow de GitHub Actions (Manual desde
Actions), primero `lib` y después `app`, para Android y Windows.

1. **rust-lib** (`.github/workflows/rust-lib.yml`) → fase `lib`:
   compila solo Rust (release), regenera los bindings de flutter_rust_bridge
   y commitea el `.so`/`.dll` prebuilt + bindings al repo.
2. **build-app** (`.github/workflows/build-app.yml`) → fase `app`:
   con `RUST_PREBUILT=1` NO compila Rust; solo empaqueta el APK / EXE.

Local (cuando haya toolchain):

```bash
# 1. Generar carpetas de plataforma (una vez)
flutter create --platforms=android,windows .

# 2. lib: bindings Rust → Dart (genera lib/src/rust)
flutter pub get
flutter_rust_bridge_codegen generate

# 3. app
flutter run -d windows   # o android
flutter build apk --release --target-platform android-arm64
```

`rust_builder/` ya está cableado (cargokit) y `rust/Cargo.toml` declara
`hf-hub`, `reqwest`, `serde`, etc.

## Seguridad

El candado PIN de Tareas/Colab Python se activa solo tocando el candado,
bloquea editar/borrar/cancelar y se desactiva pidiendo el mismo PIN;
el PIN vive solo en memoria RAM y se pierde al cerrar la app.

La pass se pide al iniciar la app y vive solo en memoria
(`lib/services/clave_sesion.dart`): no se escribe en disco. Abre
`app.db` y cifra con `CryptoVault` (AES-256-GCM + PBKDF2) las
credenciales de Colab y las claves de API (`apiKey`, `hfToken`,
`kaggleKey`). `settings.json` guarda solo config simple (tema y ruta
del SQL de cuenta): nunca pass ni credenciales.
