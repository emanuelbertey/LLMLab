# Kaggle en Dart — dataset y modelo (subir / bajar)

Cliente mínimo de la API v1 de Kaggle en Dart puro (`package:http`, ya
está en el `pubspec`). Adaptado de un cliente ya probado en uso real:
**todos los métodos aceptan la cuenta por parámetro** como
`KaggleCuenta(user, key)`, sin claves hardcodeadas.

| Archivo | Qué es |
|---|---|
| `kaggle_service.dart` | `KaggleCuenta` + `KaggleService` (subir/bajar dataset y modelo, rangos, cuota) |
| `ejemplos.dart` | Ejemplos listos para copiar (validar, subir JSONL, subir modelo, bajar, leer trozos) |

## La cuenta (`KaggleCuenta`)

Kaggle acepta dos credenciales:

- **Clave legacy** (`kaggle.json`): `username` + `key`. Viaja como
  Basic `user:key`.
- **Token nuevo** `KGAT_...` (Kaggle → Settings → Access tokens):
  viaja como Bearer; el user se ignora para auth (pero sigue haciendo
  falta para armar slugs/URLs).

```dart
final cuenta = KaggleCuenta(user: 'miusuario', key: '...'); // o KGAT_...
await KaggleService().validar(cuenta);
```

Para engancharlo a los Ajustes de `lmmlab`, agregar dos campos a
`AjustesApi` igual que `hfToken` (`kaggleUser` / `kaggleKey` en
`ajustes_api.json`) y construir la cuenta desde ahí. Ojo: hoy
`AjustesApi` guarda en claro como el resto de las claves; lo correcto
a futuro es cifrar con `CryptoVault` (ver README raíz). Nunca subir la
clave al repo.

## Subir a un DATASET

Flujo de 3 llamadas (el archivo se sube una sola vez):

1. `POST /api/v1/datasets/upload/file/{size}/{modifiedEpochSeg}`
   multipart con `fileName` + file part `file` (streaming) →
   devuelve `{token, createUrl}`.
2. `PUT createUrl` con el contenido, header `x-ms-blob-type: BlockBlob`
   y `contentLength` exacto.
3. Con el token: `POST /datasets/create/version/{owner}/{slug}`
   (si ya existe) o `POST /datasets/create/new` (si no).

```dart
final slug = await kaggle.subirDataset(
  cuenta: cuenta,
  titulo: 'mi dataset',          // slug = slugDe(titulo) si no se pasa
  archivo: File('datos.jsonl'),
  notas: 'jsonl traducido',
); // slug == 'mi-dataset'; referencia completa: '${cuenta.user}/$slug'
```

## Subir a un MODELO

Igual subida del archivo (mismos pasos 1–2), después:

1. `POST /api/v1/models/create/new` — crea el contenedor (modelo).
2. `POST /api/v1/models/{owner}/{modelo}/create/instance` — crea la
   instancia/variante con `files: [{token}]` y el `framework`
   (`other` para archivos genéricos).
3. Versiones siguientes:
   `POST /api/v1/models/{owner}/{modelo}/{framework}/{instancia}/create/version`.

```dart
final slug = await kaggle.subirModelo(
  cuenta: cuenta,
  titulo: 'mi modelo',
  archivo: File('pesos.bin'),
  instanciaSlug: 'main',
  framework: 'other',
);
```

`subirDataset`/`subirModelo` ya hacen «versión nueva, y solo si da
404/403 crear desde cero».

## Bajar

Dataset (Kaggle redirige a GCS):

- Entero: `GET /api/v1/datasets/download/{owner}/{slug}/{archivo}`
  → `descargarArchivoDataset(...)` (streaming a disco).
- Por rangos: header `Range: bytes=inicio-fin` → `leerRangoDataset(...)`
  devuelve `Uint8List` (206 = parcial; si el server responde 200 se
  recorta en cliente). Ideal para pedir trozos de 8 MiB sin bajar todo.

Modelo (NO se sirve por `datasets/download`, da 403):

- `GET /api/v1/models/{owner}/{modelo}/{framework}/{instancia}/{version}/download/{archivo}`
  → `descargarArchivoModelo(...)`.
- Sin `/{archivo}` baja la versión entera → `descargarModeloZip(...)`.

## Reglas aprendidas en uso real

- **Cuota:** 200 GB **decimales** (200.000.000.000 bytes) por espacio,
  datasets privados y modelos privados por separado (`cuotaPorEspacio`,
  y `espacioUsado(cuenta)` para ver lo usado).
- `/upload/file` **exige la file part** y la URL lleva
  `{tamaño}/{epochSegundos}`. Sin eso, Kaggle rechaza o trunca.
- El `PUT` a `createUrl` lleva `x-ms-blob-type: BlockBlob` y el largo
  exacto; se streamea con `openRead()` (nunca el archivo entero en RAM).
- **Reintentar solo lo idempotente** (GET y el PUT del blob). Los POST
  de crear/versión no se reintentan: duplican.
- Al crear versión: solo un **404/403** justifica crear de cero. Un
  error de red/auth/servidor se propaga tal cual.
- `convertToCsv: false` para no convertir binarios/JSONL.
- Slugs: minúsculas, `[a-z0-9-]` (`KaggleService.slugDe(...)`).
- Privado por defecto (`isPrivate: true` en crear).
