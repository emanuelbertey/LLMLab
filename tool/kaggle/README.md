# Kaggle en Dart, solo con token

Sin CLI de Python: habla directo con la misma API que usa el CLI oficial
(`POST https://api.kaggle.com/v1/<servicio>/<metodo>`, Bearer token).

Token: kaggle.com -> Settings -> API -> Create New Token.

```bash
export KAGGLE_API_TOKEN=tu_token
dart pub get
dart run bin/cuota.dart                                  # cuota GPU/TPU semanal
dart run bin/subir_kernel.dart tu-usuario/prueba ejemplo_kernel/kernel.py cpu
dart run bin/subir_kernel.dart tu-usuario/prueba ejemplo_kernel/kernel.py NvidiaTeslaT4
dart run bin/subir_kernel.dart tu-usuario/prueba ejemplo_kernel/kernel.py TpuV5E8 --no-run
dart run bin/estado_y_logs.dart tu-usuario prueba            # poll + log al final
dart run bin/dataset.dart crear tu-usuario mi-dataset ejemplo_dataset/datos.csv
dart run bin/dataset.dart version tu-usuario mi-dataset ejemplo_dataset/datos.csv
dart run bin/modelos.dart tu-usuario
```

Cada push de kernel crea una version nueva; `--no-run` guarda version sin
correr. Aceleradores: `NvidiaTeslaT4` (GPU T4 x2), `TpuV5E8` (TPU v5e-8),
`cpu` = sin acelerador. P100 esta retirado: Kaggle lo sustituye.
