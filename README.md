# ScanAGBC

Aplicacion Flutter para registro de paquetes en ventanilla mediante lectura de codigo de barras y OCR, con confirmacion manual y guardado en PostgreSQL.

## Funcionalidades

- Inicio de sesion con correo institucional.
- Escaneo por camara.
- Escaneo por galeria con recorte ROI para barcode y OCR.
- Confirmacion de datos con validaciones de negocio.
- Guardado en PostgreSQL con manejo de reintentos y errores transitorios.
- Soporte de sesion recordada y autenticacion biometrica.

## Requisitos

- Flutter (SDK compatible con `environment.sdk: ^3.11.0`).
- Dispositivo con camara para flujo completo.
- Conectividad hacia PostgreSQL configurado.

## Ejecucion en desarrollo

```bash
flutter pub get
flutter run \
  --dart-define=APP_ENV=dev \
  --dart-define=DB_HOST=TU_HOST \
  --dart-define=DB_PORT=5432 \
  --dart-define=DB_DATABASE=TU_DB \
  --dart-define=DB_USERNAME=TU_USER \
  --dart-define=DB_PASSWORD=TU_PASSWORD \
  --dart-define=DB_SSL=false
```

## Pruebas

```bash
flutter test
```

## Build release Android

```bash
./scripts/build_release.sh
```

## Documentacion

Documento maestro consolidado:

- [`doc/documentacion.md`](./doc/documentacion.md)

Manual de usuario:

- `doc/manual_usuario.pdf`

## Nota de seguridad

No incluir credenciales reales en codigo ni en archivos versionados.
