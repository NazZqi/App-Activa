#!/usr/bin/env bash
# Aplica supabase_schema.sql sobre un Postgres vacio (con un "auth" falso como
# el de Supabase) y corre test/sql/politicas_test.sql.
# Uso: PGHOST=... PGPORT=... PGUSER=postgres scripts/probar_sql.sh
set -euo pipefail
cd "$(dirname "$0")/.."

BD="ruteando_prueba_$$"
psql -q -d postgres -c "create database $BD"
trap 'psql -q -d postgres -c "drop database if exists $BD" >/dev/null' EXIT

psql -q -v ON_ERROR_STOP=1 -d "$BD" <<'SQL'
do $$ begin
  if not exists (select from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text);
create function auth.email() returns text language sql stable
  as $f$ select current_setting('request.jwt.claim.email', true) $f$;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
SQL

psql -q -v ON_ERROR_STOP=1 -d "$BD" -f supabase_schema.sql >/dev/null 2>&1 || {
  psql -v ON_ERROR_STOP=1 -d "$BD" -f supabase_schema.sql
  exit 1
}
# Dos veces: el esquema se vuelve a aplicar a mano en Supabase.
psql -q -v ON_ERROR_STOP=1 -d "$BD" -f supabase_schema.sql >/dev/null 2>&1
psql -q -v ON_ERROR_STOP=1 -At -o /dev/null -d "$BD" -f test/sql/politicas_test.sql
