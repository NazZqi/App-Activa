# App-Activa (Ruteando)

App Flutter + Supabase para pedidos y reparto de bidones: el administrador registra y envía pedidos, el vendedor (rol `repartidor`) los ordena y cierra la venta.

## Comandos

- Instalar: `flutter pub get`
- Ejecutar: `flutter run -d chrome`
- Demo sin Supabase ni login: `flutter run -d chrome -t lib/main_demo.dart`
- Probar: `flutter test`
- Probar la API de Vercel: `node --test test/api/*.test.js`
- Probar el esquema SQL (necesita Postgres): `scripts/probar_sql.sh`
- Lint: `flutter analyze`
- CI: `.github/workflows/ci.yml` corre las tres pruebas en cada push

## Estructura

Manda la convención de Flutter.

- `lib/` — código; `models/`, `services/`, `widgets/` y las pantallas
- `test/` — pruebas
- `api/` — funciones serverless de Vercel (`_supabase.js` es compartido, no es ruta)
- `scripts/` — build de Vercel
- `imagenes/`, `assets/` — recursos

## Reglas

- Los cambios de base de datos van en `supabase_schema.sql` y se aplican a mano en el SQL Editor de Supabase. El archivo debe poder correrse entero otra vez sin errores.
- No escribir secretos en el repositorio.
