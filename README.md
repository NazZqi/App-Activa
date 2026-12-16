# Ruteando - Optimizacion de Logistica de Ultima Milla

Ruteando es una solucion web/movil en Flutter para planificar, asignar y monitorear rutas de reparto. La aplicacion permite administrar empresas, repartidores, rutas, inventario, asignaciones y notificaciones operativas.

## Desarrollo Local

```powershell
flutter pub get
flutter run -d chrome
```

Si en Windows aparece un error de symlinks, activar Modo Programador:

```powershell
start ms-settings:developers
```

## Despliegue en Vercel

El repo incluye configuracion para Vercel:

- `vercel.json`
- `scripts/vercel_build.sh`
- `.vercelignore`

Configuracion recomendada en Vercel:

- Framework Preset: `Other`
- Build Command: `bash scripts/vercel_build.sh`
- Output Directory: `build/web`
- Install Command: `echo "Flutter dependencies are resolved in build step"`


Esta variable se usa solo en la funcion serverless `api/create-user.js`. No debe exponerse en Flutter ni usarse como `--dart-define`.

## Produccion

Antes de desplegar, ejecutar `supabase_schema.sql` en el SQL Editor de Supabase para crear tablas, seed del admin y politicas RLS.

Los mapas y rutas usan OpenStreetMap (Nominatim y OSRM publicos), sin clave. Esos servidores son para uso moderado; para trabajo diario conviene un servicio propio (ver `lib/directions_service.dart`).
