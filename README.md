<p align="center">
  <img src="capture/icon.png" alt="lmmlab" width="180">
</p>

<h1 align="center">lmmlab</h1>

Laboratorio de datasets en **Flutter + Rust**: busca y descarga datasets
de Hugging Face (por rango de filas, con split train/test), los traduce
con modelos por API key, genera datos sintéticos, valida y filtra
contaminación, además de clientes nativos en Dart de **Google Colab** y
**Kaggle**.

Corre en **Android, Windows y Linux** (notificaciones del sistema en los
tres). Tema oscuro por defecto (claro/sistema en Ajustes).

Interfaz de dos barras en las 7 secciones (Datasets, Traducir, Generar,
Validar, Colab, Kaggle, Ajustes): barra superior a lo largo con logo,
etiqueta azul de la sección a la izquierda y las pestañas de cada ventana
centradas; barra izquierda de selección con sus iconos (matraz, globo,
destellos, checklist, puzzle, K, engranaje).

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
  <img src="capture/traducir_simple.png" alt="Traducir" width="900">
  <br>
  <sub>Traducir: traducción simple de texto y dataset JSONL con
  checkpoint; solo funciona con IA (avisa si no hay API).</sub>
</p>

<p align="center">
  <img src="capture/validar_centradas.png" alt="Validar" width="900">
  <br>
  <sub>Validar: chequeos y estadísticas reales del JSONL.</sub>
</p>

<p align="center">
  <img src="capture/colab.png" alt="Cliente Colab" width="900">
  <br>
  <sub>Colab: estado compartido entre pestaña y sesiones (pill
  «Conectado y listo»), contador de pings con Log; captura en demo
  <code>--dev</code> sin cuenta.</sub>
</p>

<p align="center">
  <img src="capture/kaggle.png" alt="Kaggle" width="900">
  <br>
  <sub>Kaggle: cuota legible (GPU/TPU), Resumen/Kernel/Archivos,
  subir/bajar datasets y modelos, descarga por rangos HTTP.</sub>
</p>

<p align="center">
  <img src="capture/ajustes_centradas.png" alt="Ajustes" width="900">
  <br>
  <sub>Ajustes: una tarjeta por proveedor, una key con varios modelos;
  Kaggle, Colab, Hugging Face y tema en sus pestañas.</sub>
</p>

## Módulos

```
lib/
├─ app/                 shell de dos barras, pantallas y ajustes de API
│  ├─ app.dart          barra superior común + barra izquierda de selección
│  ├─ ajustes_api.dart  perfiles por proveedor (una key, varios modelos)
│  ├─ dev_cli.dart      modo --dev (solo Windows/Linux)
│  └─ pantallas/        datasets, traducir, generar, validar, colab, kaggle, ajustes
├─ core/notificaciones/ contrato común + Android/Linux y Windows
├─ dataset/             modelo común, repositorio JSONL, filtro, generador
├─ translate/           proveedor OpenAI-compatible, prompts, traductor
├─ validate/            detector de idioma heurístico + validador
├─ colab_cli/           cliente Colab nativo en Dart
├─ kaggle/              cliente Kaggle: cuota, subir/bajar, rangos HTTP
└─ services/            adaptadores que usa colab_cli (settings, db, crypto…)

rust/src/api/
├─ hf.rs                HF Hub oficial (hf-hub): descarga y caché
├─ dataset.rs           JSONL, contaminación por n-gramas, stats, historias
└─ subida.rs            subida a HF por la API de commits
```

## Flujo de trabajo

1. **Datasets**: buscar en Hugging Face, ver filas/tamaño reales por
   tarjeta y descargar por rango de filas (slider desde/hasta, split
   train/test); o abrir un JSONL local (Alpaca/Dolly u otro), ver
   estadísticas, quitar vacías/duplicadas y filtrar contaminación.
2. **Traducir**: traducción simple de texto (escribís y traduce al otro
   lado) y dataset JSONL por tandas con checkpoint (si se corta, reanuda
   sin repetir), progreso con velocidad/ETA, pausa y cancelar, y
   validación por retrotraducción. Solo con IA: sin API configurada
   avisa y no traduce.
3. **Generar**: datos sintéticos por plantillas o con el modelo. Crear es
   global (cantidad, usar API y selector de endpoint/modelo); sin prompt
   escondido: el pedido sale de la instrucción+entrada de la fila y se ve
   antes de generar; las filas se acumulan en Vista previa.
4. **Validar**: idioma esperado, campos vacíos, largos, duplicados,
   lenguaje ofensivo y contaminación medida contra datos de prueba
   opcionales, con estadísticas reales.
5. **Colab**: cliente nativo en `lib/colab_cli`, estado compartido entre
   pestaña y sesiones (la pestaña sabe si ya hay sesión y de qué tipo,
   sin datos inventados), pill de estado, contador total de pings con
   detalle en Log, candado PIN solo RAM en Tareas y celdas, cuaderno
   JSON guardar/abrir. Demo sin cuenta solo con `--dev` (Windows/Linux),
   rotulada «demo (--dev)».
6. **Kaggle**: cuota legible con barra (nunca JSON crudo), pestañas
   Resumen/Kernel/Archivos, subir dataset/modelo, ejecutar kernel o
   script, y descarga por rangos HTTP: `Range` en bloques de 8 MiB
   siguiendo la redirección a GCS sin enviar la autorización a Google,
   reanudable desde el parcial.
7. **Ajustes**: una tarjeta por proveedor (una key, varios modelos; sin
   tarjeta genérica), Kaggle usuario+API, Colab client ID + secret/token,
   token de HF y tema; cada Guardar avisa si guardó.

## Modo `--dev` (solo Windows/Linux)

Android lo rechaza. Entra sin la pass de arranque y permite cargar
claves por CLI (se guardan cifradas) y ver la demo de Colab sin cuenta:

```bash
lmmlab --dev \
  --api-base-url <url> --api-modelo <modelo> --add-api-key <clave> \
  --kaggle-user <usuario> --add-kaggle-token <token> \
  --add-hf-token <token>
```

## Compilar

Dos fases por workflow de GitHub Actions (manual desde Actions),
primero `lib` y después `app`, para Android, Windows y Linux.

1. **rust-lib** (`.github/workflows/rust-lib.yml`) → fase `lib`:
   compila solo Rust (release), regenera los bindings de flutter_rust_bridge
   y commitea los binarios prebuilt + bindings al repo.
2. **build-app** (`.github/workflows/build-app.yml`) → fase `app`:
   con `RUST_PREBUILT=1` NO compila Rust; empaqueta APK / EXE / bundle
   Linux, siempre con `--no-tree-shake-icons` para que el release no
   recorte los iconos de la barra izquierda. Las carpetas de plataforma
   no están en el repo: CI las genera si faltan.

Local (cuando haya toolchain):

```bash
# 1. Generar carpetas de plataforma (una vez)
flutter create --platforms=android,windows,linux .

# 2. lib: bindings Rust → Dart (genera lib/src/rust)
flutter pub get
flutter_rust_bridge_codegen generate

# 3. app
flutter run -d windows   # o android / linux
flutter build apk --release --no-tree-shake-icons --target-platform android-arm64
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
