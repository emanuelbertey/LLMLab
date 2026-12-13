<p align="center">
  <img src="capture/icon.png" alt="lmmlab" width="180">
</p>

<h1 align="center">lmmlab</h1>

A dataset lab in **Flutter + Rust**: search and download datasets from
Hugging Face (by row range, with a train/test split), translate them
with API-key models, generate synthetic data, validate and filter
contamination, plus native Dart clients for **Google Colab** and
**Kaggle**.

Runs on **Android, Windows and Linux** (system notifications on all
three). Dark theme by default (light/system in Settings).

Two-bar interface across the 7 sections (Datasets, Traducir, Generar,
Validar, Colab, Kaggle, Ajustes): a full-width top bar with the logo,
the section's blue label on the left and each window's tabs centered;
a left selection bar with its icons (flask, globe, sparkles, checklist,
puzzle, K, gear).

## Screenshots

<p align="center">
  <img src="capture/iconos_datasets_centradas.png" alt="Datasets" width="900">
  <br>
  <sub>Datasets: top bar with the blue label on the left and centered
  tabs (same in all 7 sections), left-bar icons, HF search and row
  range with train/test split.</sub>
</p>

<p align="center">
  <img src="capture/crear_pedido_exacto.png" alt="Generar" width="900">
  <br>
  <sub>Generar: the exact request sent to the model, derived from the
  same instruction stored in the row; rows accumulate across runs.</sub>
</p>

<p align="center">
  <img src="capture/python_candado_json.png" alt="Colab Python" width="900">
  <br>
  <sub>Colab Python: PIN lock (RAM only) and save/open cell notebooks
  as JSON.</sub>
</p>

<p align="center">
  <img src="capture/tareas_bloqueado.png" alt="Colab Tasks locked" width="900">
  <br>
  <sub>Colab Tasks locked with a PIN: no accidental editing or
  cancelling.</sub>
</p>

<p align="center">
  <img src="capture/traducir_simple.png" alt="Traducir" width="900">
  <br>
  <sub>Traducir: simple text translation and JSONL dataset translation
  with checkpoint; AI only (it warns when no API is configured).</sub>
</p>

<p align="center">
  <img src="capture/validar_centradas.png" alt="Validar" width="900">
  <br>
  <sub>Validar: real checks and statistics for the JSONL.</sub>
</p>

<p align="center">
  <img src="capture/colab.png" alt="Colab client" width="900">
  <br>
  <sub>Colab: state shared between the tab and sessions (the
  "Conectado y listo" pill), ping counter with a Log; screenshot in
  the <code>--dev</code> demo without an account.</sub>
</p>

<p align="center">
  <img src="capture/kaggle.png" alt="Kaggle" width="900">
  <br>
  <sub>Kaggle: readable quota (GPU/TPU), "Resumen"/"Kernel"/"Archivos"
  tabs, upload/download datasets and models, HTTP range downloads.</sub>
</p>

<p align="center">
  <img src="capture/ajustes_centradas.png" alt="Ajustes" width="900">
  <br>
  <sub>Ajustes: one card per provider, one key with several models;
  Kaggle, Colab, Hugging Face and theme in their tabs.</sub>
</p>

## Modules

```
lib/
├─ app/                 two-bar shell, screens and API settings
│  ├─ app.dart          common top bar + left selection bar
│  ├─ ajustes_api.dart  per-provider profiles (one key, several models)
│  ├─ dev_cli.dart      --dev mode (Windows/Linux only)
│  └─ pantallas/        datasets, traducir, generar, validar, colab, kaggle, ajustes
├─ core/notificaciones/ common contract + Android/Linux and Windows
├─ dataset/             common model, JSONL repository, filter, generator
├─ translate/           OpenAI-compatible provider, prompts, translator
├─ validate/            heuristic language detector + validator
├─ colab_cli/           native Colab client in Dart
├─ kaggle/              Kaggle client: quota, upload/download, HTTP ranges
└─ services/            adapters used by colab_cli (settings, db, crypto…)

rust/src/api/
├─ hf.rs                official HF Hub (hf-hub): download and cache
├─ dataset.rs           JSONL, n-gram contamination, stats, stories
└─ subida.rs            upload to HF via the commits API
```

## Workflow

1. **Datasets**: search Hugging Face, see real row counts/size per card
   and download by row range (from/to slider, train/test split); or
   open a local JSONL (Alpaca/Dolly or other), view statistics, drop
   empty/duplicate rows and filter contamination.
2. **Traducir**: simple text translation (type and it translates on
   the other side) and JSONL dataset translation in batches with a
   checkpoint (if it stops, it resumes without repeating), progress
   with speed/ETA, pause and cancel, and back-translation validation.
   AI only: with no API configured it warns and does not translate.
3. **Generar**: synthetic data from templates or with the model.
   "Crear" is global (quantity, use API and endpoint/model picker); no
   hidden prompt: the request comes from the row's
   instruction+input and is shown before generating; rows accumulate
   in "Vista previa".
4. **Validar**: expected language, empty fields, lengths, duplicates,
   offensive language and contamination measured against optional test
   data, with real statistics.
5. **Colab**: native client in `lib/colab_cli`, state shared between
   the tab and sessions (the tab knows whether a session already
   exists and of what type, no invented data), status pill, total ping
   counter with details in Log, RAM-only PIN lock in Tasks and cells,
   save/open JSON notebooks. Account-free demo only with `--dev`
   (Windows/Linux), labeled "demo (--dev)".
6. **Kaggle**: readable quota with a bar (never raw JSON),
   "Resumen"/"Kernel"/"Archivos" tabs, upload dataset/model, run a
   kernel or script, and HTTP range downloads: `Range` in 8 MiB
   blocks following the redirect to GCS without sending the
   authorization to Google, resumable from the partial file.
7. **Ajustes**: one card per provider (one key, several models; no
   generic card), Kaggle user+API, Colab client ID + secret/token, HF
   token and theme; every Save reports whether it saved.

## `--dev` mode (Windows/Linux only)

Android rejects it. It starts without the startup password, lets you
load keys via CLI (stored encrypted) and shows the Colab demo without
an account:

```bash
lmmlab --dev \
  --api-base-url <url> --api-modelo <model> --add-api-key <key> \
  --kaggle-user <user> --add-kaggle-token <token> \
  --add-hf-token <token>
```

## Building

Two phases via GitHub Actions workflows (run manually from Actions),
first `lib`, then `app`, for Android, Windows and Linux.

1. **rust-lib** (`.github/workflows/rust-lib.yml`) → `lib` phase:
   builds Rust only (release), regenerates the flutter_rust_bridge
   bindings and commits the prebuilt binaries + bindings to the repo.
2. **build-app** (`.github/workflows/build-app.yml`) → `app` phase:
   with `RUST_PREBUILT=1` it does NOT build Rust; it packages the APK /
   EXE / Linux bundle, always with `--no-tree-shake-icons` so the
   release does not strip the left-bar icons. The platform folders are
   not in the repo: CI generates them if missing.

Locally (when a toolchain is available):

```bash
# 1. Generate platform folders (once)
flutter create --platforms=android,windows,linux .

# 2. lib: Rust → Dart bindings (generates lib/src/rust)
flutter pub get
flutter_rust_bridge_codegen generate

# 3. app
flutter run -d windows   # or android / linux
flutter build apk --release --no-tree-shake-icons --target-platform android-arm64
```

`rust_builder/` is already wired up (cargokit) and `rust/Cargo.toml`
declares `hf-hub`, `reqwest`, `serde`, etc.

## Security

The Tasks/Colab Python PIN lock activates only by tapping the lock,
blocks editing/deleting/cancelling and deactivates by asking for the
same PIN; the PIN lives only in RAM and is lost when the app closes.

The password is asked at app startup and lives only in memory
(`lib/services/clave_sesion.dart`): it is never written to disk. It
opens `app.db` and encrypts, with `CryptoVault` (AES-256-GCM +
PBKDF2), the Colab credentials and API keys (`apiKey`, `hfToken`,
`kaggleKey`). `settings.json` stores only simple config (theme and
account SQL path): never the password or credentials.
