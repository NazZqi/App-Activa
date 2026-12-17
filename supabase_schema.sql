-- Esquema base para Ruteando con Supabase Auth + Supabase REST.
-- Ejecutar en Supabase SQL Editor antes de desplegar a produccion.

create table if not exists public.empresas (
  id text primary key,
  nombre text,
  rut text,
  correo text,
  telefono text,
  direccion text,
  admin_email text,
  admin_uid text,
  actualizado timestamptz default now()
);

create table if not exists public.usuarios_empresas (
  id text primary key,
  empresa_key text not null references public.empresas(id) on delete cascade,
  "empresaKey" text,
  actualizado timestamptz default now()
);

create table if not exists public.roles_usuarios (
  id text primary key,
  rol text not null default 'admin',
  deshabilitado boolean not null default false,
  "debeCambiarContrasena" boolean not null default false,
  "contrasenaTemporalVisible" text,
  actualizado timestamptz default now()
);

create table if not exists public.perfiles_usuarios (
  id text primary key,
  nombre text,
  email text,
  telefono text,
  region text,
  comuna text,
  direccion text,
  actualizado timestamptz default now()
);

create table if not exists public.conductores_empresas (
  id text primary key,
  lista jsonb not null default '[]'::jsonb,
  actualizado timestamptz default now()
);

create table if not exists public.rutas_asignadas (
  id text primary key,
  email text,
  ruta jsonb not null default '{}'::jsonb,
  actualizado timestamptz default now()
);

create table if not exists public.notificaciones_rutas (
  id text primary key,
  email text,
  notificacion jsonb not null default '{}'::jsonb,
  actualizado timestamptz default now()
);

create table if not exists public.notificaciones_internas (
  id text primary key,
  lista jsonb not null default '[]'::jsonb,
  actualizado timestamptz default now()
);

create table if not exists public.asignaciones_globales (
  id text primary key,
  lista jsonb not null default '[]'::jsonb,
  actualizado timestamptz default now()
);

create table if not exists public.historial_rutas_terminadas (
  id text primary key,
  lista jsonb not null default '[]'::jsonb,
  actualizado timestamptz default now()
);

create table if not exists public.inventario_productos (
  empresa_key text not null,
  id text not null,
  nombre text,
  categoria text,
  descripcion text,
  "stockActual" integer not null default 0,
  "stockMinimo" integer not null default 0,
  unidad text,
  "precioUnidad" integer not null default 0,
  estado text,
  actualizado timestamptz default now(),
  primary key (empresa_key, id)
);

alter table if exists public.inventario_productos
  add column if not exists "precioUnidad" integer not null default 0;

create table if not exists public.inventario_stock_repartidores (
  empresa_key text not null,
  id text not null,
  nombre text,
  email text,
  "bidonesCargados" integer not null default 0,
  "bidonesEntregados" integer not null default 0,
  "bidonesRetornados" integer not null default 0,
  "bidonesDanados" integer not null default 0,
  "stockPendiente" integer not null default 0,
  actualizado timestamptz default now(),
  primary key (empresa_key, id)
);

create table if not exists public.inventario_movimientos (
  empresa_key text not null,
  id text not null,
  "productoId" text,
  "productoNombre" text,
  tipo text,
  cantidad integer not null default 0,
  responsable text,
  email text,
  observacion text,
  fecha timestamptz,
  primary key (empresa_key, id)
);

-- ============================================================
-- SEGURIDAD PRODUCCION
-- ============================================================

insert into public.roles_usuarios (
  id,
  rol,
  deshabilitado,
  "debeCambiarContrasena",
  "contrasenaTemporalVisible",
  actualizado
) values (
  'admin@ruteando.cl',
  'admin',
  false,
  false,
  null,
  now()
) on conflict (id) do update set
  rol = excluded.rol,
  deshabilitado = excluded.deshabilitado,
  "debeCambiarContrasena" = excluded."debeCambiarContrasena",
  actualizado = now();

insert into public.perfiles_usuarios (
  id,
  nombre,
  email,
  actualizado
) values (
  'admin@ruteando.cl',
  'Administrador Ruteando',
  'admin@ruteando.cl',
  now()
) on conflict (id) do update set
  nombre = excluded.nombre,
  email = excluded.email,
  actualizado = now();

create or replace function public.ruteando_usuario_email()
returns text
language sql
stable
as $$
  select lower(coalesce(auth.email(), ''));
$$;

create or replace function public.ruteando_es_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.roles_usuarios
    where id = public.ruteando_usuario_email()
      and rol = 'admin'
      and deshabilitado = false
  );
$$;

grant execute on function public.ruteando_usuario_email() to authenticated;
grant execute on function public.ruteando_es_admin() to authenticated;

grant select, insert, update, delete on public.empresas to authenticated;
grant select, insert, update, delete on public.usuarios_empresas to authenticated;
grant select, insert, update, delete on public.roles_usuarios to authenticated;
grant select, insert, update, delete on public.perfiles_usuarios to authenticated;
grant select, insert, update, delete on public.conductores_empresas to authenticated;
grant select, insert, update, delete on public.rutas_asignadas to authenticated;
grant select, insert, update, delete on public.notificaciones_rutas to authenticated;
grant select, insert, update, delete on public.notificaciones_internas to authenticated;
grant select, insert, update, delete on public.asignaciones_globales to authenticated;
grant select, insert, update, delete on public.historial_rutas_terminadas to authenticated;
grant select, insert, update, delete on public.inventario_productos to authenticated;
grant select, insert, update, delete on public.inventario_stock_repartidores to authenticated;
grant select, insert, update, delete on public.inventario_movimientos to authenticated;

alter table public.empresas enable row level security;
alter table public.usuarios_empresas enable row level security;
alter table public.roles_usuarios enable row level security;
alter table public.perfiles_usuarios enable row level security;
alter table public.conductores_empresas enable row level security;
alter table public.rutas_asignadas enable row level security;
alter table public.notificaciones_rutas enable row level security;
alter table public.notificaciones_internas enable row level security;
alter table public.asignaciones_globales enable row level security;
alter table public.historial_rutas_terminadas enable row level security;
alter table public.inventario_productos enable row level security;
alter table public.inventario_stock_repartidores enable row level security;
alter table public.inventario_movimientos enable row level security;

drop policy if exists "empresas_admin_total" on public.empresas;
create policy "empresas_admin_total" on public.empresas
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "empresas_usuario_lectura" on public.empresas;
create policy "empresas_usuario_lectura" on public.empresas
  for select to authenticated
  using (
    public.ruteando_es_admin()
    or exists (
      select 1 from public.usuarios_empresas ue
      where ue.id = public.ruteando_usuario_email()
        and ue.empresa_key = empresas.id
    )
  );

drop policy if exists "usuarios_empresas_admin_total" on public.usuarios_empresas;
create policy "usuarios_empresas_admin_total" on public.usuarios_empresas
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "usuarios_empresas_usuario_lectura" on public.usuarios_empresas;
create policy "usuarios_empresas_usuario_lectura" on public.usuarios_empresas
  for select to authenticated
  using (id = public.ruteando_usuario_email() or public.ruteando_es_admin());

drop policy if exists "roles_admin_total" on public.roles_usuarios;
create policy "roles_admin_total" on public.roles_usuarios
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "roles_usuario_lectura" on public.roles_usuarios;
create policy "roles_usuario_lectura" on public.roles_usuarios
  for select to authenticated
  using (id = public.ruteando_usuario_email() or public.ruteando_es_admin());

drop policy if exists "roles_usuario_registro_repartidor" on public.roles_usuarios;
create policy "roles_usuario_registro_repartidor" on public.roles_usuarios
  for insert to authenticated
  with check (
    id = public.ruteando_usuario_email()
    and rol = 'repartidor'
    and deshabilitado = false
  );

drop policy if exists "roles_usuario_actualiza_contrasena" on public.roles_usuarios;
create policy "roles_usuario_actualiza_contrasena" on public.roles_usuarios
  for update to authenticated
  using (
    id = public.ruteando_usuario_email()
    and rol = 'repartidor'
    and deshabilitado = false
  )
  with check (
    id = public.ruteando_usuario_email()
    and rol = 'repartidor'
    and deshabilitado = false
  );

drop policy if exists "perfiles_usuario_total" on public.perfiles_usuarios;
create policy "perfiles_usuario_total" on public.perfiles_usuarios
  for all to authenticated
  using (id = public.ruteando_usuario_email() or public.ruteando_es_admin())
  with check (id = public.ruteando_usuario_email() or public.ruteando_es_admin());

drop policy if exists "conductores_admin_total" on public.conductores_empresas;
create policy "conductores_admin_total" on public.conductores_empresas
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "rutas_admin_total" on public.rutas_asignadas;
create policy "rutas_admin_total" on public.rutas_asignadas
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "rutas_conductor_propia" on public.rutas_asignadas;
create policy "rutas_conductor_propia" on public.rutas_asignadas
  for all to authenticated
  using (lower(coalesce(email, id)) = public.ruteando_usuario_email())
  with check (lower(coalesce(email, id)) = public.ruteando_usuario_email());

drop policy if exists "notificaciones_rutas_admin_total" on public.notificaciones_rutas;
create policy "notificaciones_rutas_admin_total" on public.notificaciones_rutas
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "notificaciones_rutas_conductor_propia" on public.notificaciones_rutas;
create policy "notificaciones_rutas_conductor_propia" on public.notificaciones_rutas
  for all to authenticated
  using (lower(coalesce(email, id)) = public.ruteando_usuario_email())
  with check (lower(coalesce(email, id)) = public.ruteando_usuario_email());

drop policy if exists "notificaciones_internas_usuario" on public.notificaciones_internas;
create policy "notificaciones_internas_usuario" on public.notificaciones_internas
  for all to authenticated
  using (id = public.ruteando_usuario_email() or public.ruteando_es_admin())
  with check (id = public.ruteando_usuario_email() or public.ruteando_es_admin());

drop policy if exists "asignaciones_admin_total" on public.asignaciones_globales;
create policy "asignaciones_admin_total" on public.asignaciones_globales
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "historial_autenticados" on public.historial_rutas_terminadas;
create policy "historial_autenticados" on public.historial_rutas_terminadas
  for all to authenticated
  using (public.ruteando_es_admin() or id = public.ruteando_usuario_email())
  with check (public.ruteando_es_admin() or id = public.ruteando_usuario_email());

drop policy if exists "inventario_productos_admin_total" on public.inventario_productos;
create policy "inventario_productos_admin_total" on public.inventario_productos
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "inventario_stock_admin_total" on public.inventario_stock_repartidores;
create policy "inventario_stock_admin_total" on public.inventario_stock_repartidores
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "inventario_movimientos_admin_total" on public.inventario_movimientos;
create policy "inventario_movimientos_admin_total" on public.inventario_movimientos
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

-- ============================================================
-- PEDIDOS (venta y reparto de bidones)
-- ============================================================

create table if not exists public.pedidos (
  id text primary key,
  vendedor_email text not null,
  cliente text not null,
  direccion text not null,
  telefono text not null,
  zona text not null default '',
  notas text not null default '',
  bidones_solicitados integer not null check (bidones_solicitados > 0),
  prioridad boolean not null default false,
  orden integer not null default 0,
  estado text not null default 'pendiente'
    check (estado in ('pendiente', 'completado')),
  bidones integer check (bidones > 0),
  precio integer check (precio > 0),
  documento text check (documento in ('boleta', 'factura')),
  forma_pago text check (
    forma_pago in ('efectivo', 'tarjeta', 'transferencia', 'link_pago')
  ),
  creado timestamptz not null default now(),
  completado timestamptz,
  -- Un pedido completado siempre lleva los datos de la venta.
  check (
    estado = 'pendiente'
    or (
      bidones is not null and precio is not null and documento is not null
      and forma_pago is not null and completado is not null
    )
  )
);

create index if not exists pedidos_vendedor_idx
  on public.pedidos (vendedor_email, estado);

-- Lo que se entrego en la venta, por producto: [{id, nombre, cantidad}].
alter table public.pedidos add column if not exists productos jsonb
  not null default '[]'::jsonb;

-- Datos que el vendedor anota cuando el cliente pide factura, y si el
-- administrador ya la emitio.
alter table public.pedidos add column if not exists factura_rut text;
alter table public.pedidos add column if not exists factura_razon_social text;
alter table public.pedidos add column if not exists factura_giro text;
alter table public.pedidos add column if not exists facturada boolean
  not null default false;

create or replace function public.ruteando_es_vendedor_activo()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.roles_usuarios
    where id = public.ruteando_usuario_email()
      and rol = 'repartidor'
      and deshabilitado = false
  );
$$;

grant execute on function public.ruteando_es_vendedor_activo() to authenticated;

-- El registro es publico y cualquiera queda como repartidor: solo se confia en
-- quien ya recibio un pedido (el primero solo puede enviarlo un admin).
create or replace function public.ruteando_es_vendedor_autorizado()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.ruteando_es_vendedor_activo() and exists (
    select 1
    from public.pedidos
    where vendedor_email = public.ruteando_usuario_email()
  );
$$;

grant execute on function public.ruteando_es_vendedor_autorizado() to authenticated;
grant select, insert, update, delete on public.pedidos to authenticated;
alter table public.pedidos enable row level security;

drop policy if exists "pedidos_admin_total" on public.pedidos;
create policy "pedidos_admin_total" on public.pedidos
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "pedidos_vendedor_lectura" on public.pedidos;
create policy "pedidos_vendedor_lectura" on public.pedidos
  for select to authenticated
  using (
    public.ruteando_es_vendedor_activo()
    and vendedor_email = public.ruteando_usuario_email()
  );

drop policy if exists "pedidos_vendedor_alta" on public.pedidos;
create policy "pedidos_vendedor_alta" on public.pedidos
  for insert to authenticated
  with check (
    public.ruteando_es_vendedor_autorizado()
    and vendedor_email = public.ruteando_usuario_email()
    and estado = 'pendiente'
  );

-- El vendedor ordena y completa sus pedidos; ya completados no se editan.
drop policy if exists "pedidos_vendedor_cambio" on public.pedidos;
create policy "pedidos_vendedor_cambio" on public.pedidos
  for update to authenticated
  using (
    public.ruteando_es_vendedor_activo()
    and vendedor_email = public.ruteando_usuario_email()
    and estado = 'pendiente'
  )
  -- Marcar una venta como facturada es cosa del administrador.
  with check (
    vendedor_email = public.ruteando_usuario_email()
    and facturada = false
  );

-- Ultima posicion de cada vendedor, para armar la ruta desde donde esta.
create table if not exists public.ubicaciones_vendedores (
  email text primary key,
  lat double precision not null,
  lng double precision not null,
  actualizado timestamptz not null default now()
);

grant select, insert, update, delete on public.ubicaciones_vendedores
  to authenticated;
alter table public.ubicaciones_vendedores enable row level security;

drop policy if exists "ubicaciones_admin_total" on public.ubicaciones_vendedores;
create policy "ubicaciones_admin_total" on public.ubicaciones_vendedores
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

drop policy if exists "ubicaciones_vendedor_propia"
  on public.ubicaciones_vendedores;
create policy "ubicaciones_vendedor_propia" on public.ubicaciones_vendedores
  for all to authenticated
  using (
    public.ruteando_es_vendedor_activo()
    and email = public.ruteando_usuario_email()
  )
  with check (
    public.ruteando_es_vendedor_activo()
    and email = public.ruteando_usuario_email()
  );

-- ============================================================
-- CLIENTES (para no volver a digitar sus datos en cada pedido)
-- ============================================================

create table if not exists public.clientes (
  id text primary key, -- nombre|direccion normalizados
  nombre text not null,
  direccion text not null,
  zona text not null default '',
  telefono text not null default '',
  notas text not null default '',
  creado timestamptz not null default now()
);

grant select, insert, update, delete on public.clientes to authenticated;
alter table public.clientes enable row level security;

drop policy if exists "clientes_admin_total" on public.clientes;
create policy "clientes_admin_total" on public.clientes
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

-- El vendedor los consulta y solo el admin los corrige. Agregar nuevos lo
-- puede cualquier repartidor activo: crear un cliente no revela los demas.
drop policy if exists "clientes_vendedor_lectura" on public.clientes;
create policy "clientes_vendedor_lectura" on public.clientes
  for select to authenticated
  using (public.ruteando_es_vendedor_autorizado());

drop policy if exists "clientes_vendedor_alta" on public.clientes;
create policy "clientes_vendedor_alta" on public.clientes
  for insert to authenticated
  with check (public.ruteando_es_vendedor_activo());

-- Datos para emitirle facturas a un cliente (los completa el administrador).
alter table public.clientes add column if not exists rut text not null default '';
alter table public.clientes add column if not exists razon_social text
  not null default '';
alter table public.clientes add column if not exists giro text not null default '';

-- ============================================================
-- CARGA DEL CAMION (lo que cada vendedor se lleva, por producto y dia)
-- ============================================================

create table if not exists public.cargas_vendedor (
  id text primary key, -- correo_fecha_producto
  vendedor_email text not null,
  fecha date not null,
  producto_id text not null,
  producto_nombre text not null default '',
  cargados integer not null default 0 check (cargados >= 0),
  retornados integer not null default 0 check (retornados >= 0),
  danados integer not null default 0 check (danados >= 0),
  actualizado timestamptz not null default now()
);

create index if not exists cargas_vendedor_fecha_idx
  on public.cargas_vendedor (fecha, vendedor_email);

grant select, insert, update, delete on public.cargas_vendedor to authenticated;
alter table public.cargas_vendedor enable row level security;

drop policy if exists "cargas_admin_total" on public.cargas_vendedor;
create policy "cargas_admin_total" on public.cargas_vendedor
  for all to authenticated
  using (public.ruteando_es_admin())
  with check (public.ruteando_es_admin());

-- Cada vendedor declara y corrige solo su propia carga.
drop policy if exists "cargas_vendedor_propia" on public.cargas_vendedor;
create policy "cargas_vendedor_propia" on public.cargas_vendedor
  for all to authenticated
  using (
    public.ruteando_es_vendedor_activo()
    and vendedor_email = public.ruteando_usuario_email()
  )
  with check (
    public.ruteando_es_vendedor_activo()
    and vendedor_email = public.ruteando_usuario_email()
  );

-- El vendedor elige de los productos que creo el administrador.
drop policy if exists "inventario_productos_vendedor_lectura"
  on public.inventario_productos;
create policy "inventario_productos_vendedor_lectura"
  on public.inventario_productos
  for select to authenticated
  using (public.ruteando_es_vendedor_activo());
