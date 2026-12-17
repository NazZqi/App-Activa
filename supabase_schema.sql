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
-- Son opcionales: el Excel de clientes no los trae, asi que pueden quedar en
-- NULL hasta que se factura.
alter table public.clientes add column if not exists rut text;
alter table public.clientes add column if not exists razon_social text;
alter table public.clientes add column if not exists giro text;

-- Si las columnas ya existian con "not null default ''", se sueltan y los
-- vacios pasan a NULL (se puede repetir sin dano).
alter table public.clientes alter column rut drop not null;
alter table public.clientes alter column rut drop default;
alter table public.clientes alter column razon_social drop not null;
alter table public.clientes alter column razon_social drop default;
alter table public.clientes alter column giro drop not null;
alter table public.clientes alter column giro drop default;
update public.clientes set rut = null where rut = '';
update public.clientes set razon_social = null where razon_social = '';
update public.clientes set giro = null where giro = '';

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

-- ============================================================
-- SEGURIDAD: la clave temporal nunca se guarda
-- ============================================================

update public.roles_usuarios
  set "contrasenaTemporalVisible" = '****'
  where "contrasenaTemporalVisible" is distinct from '****'
    and "contrasenaTemporalVisible" is not null;

-- Las listas de conductores antiguas tambien la guardaban.
update public.conductores_empresas
  set lista = (
    select coalesce(jsonb_agg(item - 'contrasenaTemporal'), '[]'::jsonb)
    from jsonb_array_elements(lista) as item
  )
  where jsonb_typeof(lista) = 'array'
    and lista::text like '%contrasenaTemporal%';

alter table public.roles_usuarios
  drop constraint if exists roles_sin_clave_visible;
alter table public.roles_usuarios
  add constraint roles_sin_clave_visible check (
    "contrasenaTemporalVisible" is null or "contrasenaTemporalVisible" = '****'
  );

-- Id de una cuenta por correo, para las funciones de Vercel (service role).
create or replace function public.ruteando_auth_user_id(correo text)
returns text
language sql
stable
security definer
set search_path = public, auth
as $$
  select id::text from auth.users where lower(email) = lower(correo) limit 1;
$$;

revoke all on function public.ruteando_auth_user_id(text)
  from public, anon, authenticated;
grant execute on function public.ruteando_auth_user_id(text) to service_role;

-- Intentos de registro por IP (solo los lee y escribe el service role).
create table if not exists public.registro_intentos (
  id bigserial primary key,
  ip text not null,
  creado timestamptz not null default now()
);

create index if not exists registro_intentos_ip_idx
  on public.registro_intentos (ip, creado);

alter table public.registro_intentos enable row level security;
revoke all on public.registro_intentos from anon, authenticated;

-- ============================================================
-- STOCK: movimientos en una sola transaccion
-- ============================================================

create or replace function public.ruteando_estado_stock(stock integer)
returns text
language sql
immutable
as $$
  select case
    when stock = 0 then 'No disponible'
    when stock <= 10 then 'Stock bajo'
    else 'Disponible'
  end;
$$;

-- Stock que queda tras aplicar (o deshacer, con revertir) un movimiento.
create or replace function public.ruteando_stock_tras_movimiento(
  actual integer,
  tipo text,
  cantidad integer,
  revertir boolean default false
)
returns integer
language sql
immutable
as $$
  select case
    when tipo in ('Entrada', 'Devolucion') then
      actual + case when revertir then -cantidad else cantidad end
    when tipo in ('Salida', 'Dano', 'Perdida') then
      actual + case when revertir then cantidad else -cantidad end
    -- Ajuste: fija el stock; deshacerlo no cambia nada.
    else case when revertir then actual else cantidad end
  end;
$$;

-- Corre con los permisos de quien llama: las policies siguen mandando.
create or replace function public.ruteando_registrar_movimiento(
  p_empresa_key text,
  p_movimiento jsonb
)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_cantidad integer := (p_movimiento ->> 'cantidad')::integer;
  v_producto text := p_movimiento ->> 'productoId';
  v_actual integer;
  v_nuevo integer;
begin
  if v_cantidad is null or v_cantidad < 0 then
    raise exception 'La cantidad no es valida.';
  end if;

  select "stockActual" into v_actual
  from inventario_productos
  where empresa_key = p_empresa_key and id = v_producto
  for update;
  if not found then
    raise exception 'El producto seleccionado no existe.';
  end if;

  v_nuevo := ruteando_stock_tras_movimiento(
    v_actual, p_movimiento ->> 'tipo', v_cantidad
  );
  if v_nuevo < 0 then
    raise exception 'El movimiento dejaria el stock en negativo.';
  end if;

  update inventario_productos
  set "stockActual" = v_nuevo,
      estado = ruteando_estado_stock(v_nuevo),
      actualizado = now()
  where empresa_key = p_empresa_key and id = v_producto;

  insert into inventario_movimientos (
    empresa_key, id, "productoId", "productoNombre", tipo, cantidad,
    responsable, email, observacion, fecha
  ) values (
    p_empresa_key,
    coalesce(
      nullif(p_movimiento ->> 'id', ''),
      'movimiento_' || (extract(epoch from clock_timestamp()) * 1000000)::bigint || '_' || substr(md5(random()::text), 1, 6)
    ),
    v_producto,
    p_movimiento ->> 'productoNombre',
    p_movimiento ->> 'tipo',
    v_cantidad,
    p_movimiento ->> 'responsable',
    p_movimiento ->> 'email',
    p_movimiento ->> 'observacion',
    now()
  );

  return v_nuevo;
end;
$$;

create or replace function public.ruteando_eliminar_movimiento(
  p_empresa_key text,
  p_id text
)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_mov inventario_movimientos%rowtype;
  v_actual integer;
  v_nuevo integer;
begin
  select * into v_mov
  from inventario_movimientos
  where empresa_key = p_empresa_key and id = p_id
  for update;
  if not found then
    raise exception 'El movimiento ya no existe.';
  end if;

  select "stockActual" into v_actual
  from inventario_productos
  where empresa_key = p_empresa_key and id = v_mov."productoId"
  for update;

  if found then
    v_nuevo := ruteando_stock_tras_movimiento(
      v_actual, v_mov.tipo, v_mov.cantidad, true
    );
    if v_nuevo < 0 then
      raise exception 'Eliminar el movimiento dejaria el stock en negativo.';
    end if;
    update inventario_productos
    set "stockActual" = v_nuevo,
        estado = ruteando_estado_stock(v_nuevo),
        actualizado = now()
    where empresa_key = p_empresa_key and id = v_mov."productoId";
  end if;

  delete from inventario_movimientos
  where empresa_key = p_empresa_key and id = p_id;

  return v_nuevo;
end;
$$;

-- Edita un producto; si cambia el stock deja un "Ajuste" en el historial.
create or replace function public.ruteando_actualizar_producto(
  p_empresa_key text,
  p_producto jsonb,
  p_responsable text default '',
  p_email text default ''
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id text := p_producto ->> 'id';
  v_actual integer;
  v_nuevo integer := (p_producto ->> 'stockActual')::integer;
begin
  select "stockActual" into v_actual
  from inventario_productos
  where empresa_key = p_empresa_key and id = v_id
  for update;
  if not found then
    raise exception 'No se encontro el producto para actualizar.';
  end if;
  if v_nuevo is null or v_nuevo < 0 then
    raise exception 'El stock no es valido.';
  end if;

  update inventario_productos
  set nombre = p_producto ->> 'nombre',
      categoria = p_producto ->> 'categoria',
      descripcion = p_producto ->> 'descripcion',
      "stockActual" = v_nuevo,
      "stockMinimo" = coalesce((p_producto ->> 'stockMinimo')::integer, 0),
      unidad = p_producto ->> 'unidad',
      "precioUnidad" = coalesce((p_producto ->> 'precioUnidad')::integer, 0),
      estado = ruteando_estado_stock(v_nuevo),
      actualizado = now()
  where empresa_key = p_empresa_key and id = v_id;

  if v_nuevo <> v_actual then
    insert into inventario_movimientos (
      empresa_key, id, "productoId", "productoNombre", tipo, cantidad,
      responsable, email, observacion, fecha
    ) values (
      p_empresa_key,
      'movimiento_' || (extract(epoch from clock_timestamp()) * 1000000)::bigint || '_' || substr(md5(random()::text), 1, 6),
      v_id,
      p_producto ->> 'nombre',
      'Ajuste',
      v_nuevo,
      p_responsable,
      p_email,
      'Edicion del producto (antes ' || v_actual || ')',
      now()
    );
  end if;
end;
$$;

grant execute on function public.ruteando_registrar_movimiento(text, jsonb)
  to authenticated;
grant execute on function public.ruteando_eliminar_movimiento(text, text)
  to authenticated;
grant execute on function
  public.ruteando_actualizar_producto(text, jsonb, text, text)
  to authenticated;

-- La carga del camion sale de bodega y lo retornado vuelve. Lo danado ya
-- salio con la carga: no vuelve.
create or replace function public.ruteando_carga_a_bodega()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_antes integer := 0;
  v_despues integer := 0;
  v_sale integer;
  v_producto text;
  v_key text;
  v_nombre text;
  v_actual integer;
  v_nuevo integer;
  v_fila cargas_vendedor%rowtype;
begin
  if tg_op in ('UPDATE', 'DELETE') then
    v_antes := old.cargados - old.retornados;
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_despues := new.cargados - new.retornados;
    v_fila := new;
  else
    v_fila := old;
  end if;

  v_sale := v_despues - v_antes;
  if v_sale = 0 then
    return coalesce(new, old);
  end if;

  select empresa_key, "stockActual", nombre
    into v_key, v_actual, v_nombre
  from inventario_productos
  where id = v_fila.producto_id
  order by actualizado desc nulls last
  limit 1
  for update;
  -- Un producto que el admin ya borro no bloquea la carga.
  if not found then
    return coalesce(new, old);
  end if;

  v_nuevo := v_actual - v_sale;
  if v_nuevo < 0 then
    raise exception 'En bodega quedan % de %: no alcanza para cargar %.',
      v_actual, v_nombre, v_sale;
  end if;

  update inventario_productos
  set "stockActual" = v_nuevo,
      estado = ruteando_estado_stock(v_nuevo),
      actualizado = now()
  where empresa_key = v_key and id = v_fila.producto_id;

  insert into inventario_movimientos (
    empresa_key, id, "productoId", "productoNombre", tipo, cantidad,
    responsable, email, observacion, fecha
  ) values (
    v_key,
    'movimiento_' || (extract(epoch from clock_timestamp()) * 1000000)::bigint || '_' || substr(md5(random()::text), 1, 6),
    v_fila.producto_id,
    v_nombre,
    case when v_sale > 0 then 'Salida' else 'Devolucion' end,
    abs(v_sale),
    v_fila.vendedor_email,
    v_fila.vendedor_email,
    'Carga del camion del ' || v_fila.fecha,
    now()
  );

  return coalesce(new, old);
end;
$$;

drop trigger if exists cargas_vendedor_bodega on public.cargas_vendedor;
create trigger cargas_vendedor_bodega
  after insert or update of cargados, retornados or delete
  on public.cargas_vendedor
  for each row execute function public.ruteando_carga_a_bodega();

-- Tabla sin uso: el stock del camion sale de cargas_vendedor y pedidos.
comment on table public.inventario_stock_repartidores is
  'Obsoleta: no la usa la app. Se puede borrar.';

-- ============================================================
-- PEDIDOS: no entregado, por cobrar (fiado) y datos protegidos
-- ============================================================

alter table public.pedidos add column if not exists motivo_no_entrega text
  not null default '';
alter table public.pedidos add column if not exists no_entregado timestamptz;
-- Las ventas anteriores se cobraron al momento.
alter table public.pedidos add column if not exists pagado boolean
  not null default true;
alter table public.pedidos add column if not exists pagado_en timestamptz;

alter table public.pedidos drop constraint if exists pedidos_estado_check;
alter table public.pedidos add constraint pedidos_estado_check
  check (estado in ('pendiente', 'completado', 'no_entregado'));

alter table public.pedidos drop constraint if exists pedidos_forma_pago_check;
alter table public.pedidos add constraint pedidos_forma_pago_check check (
  forma_pago in (
    'efectivo', 'tarjeta', 'transferencia', 'link_pago', 'por_cobrar'
  )
);

-- Un pedido completado siempre lleva los datos de la venta.
alter table public.pedidos drop constraint if exists pedidos_check;
alter table public.pedidos drop constraint if exists pedidos_completado_con_venta;
alter table public.pedidos add constraint pedidos_completado_con_venta check (
  estado <> 'completado'
  or (
    bidones is not null and precio is not null and documento is not null
    and forma_pago is not null and completado is not null
  )
);

-- El vendedor solo ordena, cierra o marca "no entregado": los datos del
-- pedido, la factura y el cobro los maneja el administrador.
create or replace function public.ruteando_pedidos_proteger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.estado = 'completado' and old.estado is distinct from 'completado' then
    new.pagado := new.forma_pago is distinct from 'por_cobrar';
    new.pagado_en := case when new.pagado then now() end;
  end if;

  if ruteando_es_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
    or new.vendedor_email is distinct from old.vendedor_email
    or new.cliente is distinct from old.cliente
    or new.direccion is distinct from old.direccion
    or new.telefono is distinct from old.telefono
    or new.zona is distinct from old.zona
    or new.notas is distinct from old.notas
    or new.bidones_solicitados is distinct from old.bidones_solicitados
    or new.creado is distinct from old.creado
  then
    raise exception 'Solo el administrador puede cambiar los datos del pedido.';
  end if;

  new.facturada := old.facturada;
  if not (new.estado = 'completado' and old.estado is distinct from 'completado')
  then
    new.pagado := old.pagado;
    new.pagado_en := old.pagado_en;
  end if;
  return new;
end;
$$;

drop trigger if exists pedidos_proteger on public.pedidos;
create trigger pedidos_proteger
  before update on public.pedidos
  for each row execute function public.ruteando_pedidos_proteger();

-- Guarda el orden de toda la ruta en una sola transaccion. Devuelve cuantos
-- pedidos cambio (los que ya no estan pendientes no cuentan).
create or replace function public.ruteando_guardar_orden(p_orden jsonb)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_cambiados integer;
begin
  update pedidos p
  set orden = (x ->> 'orden')::integer,
      prioridad = (x ->> 'prioridad')::boolean
  from jsonb_array_elements(p_orden) as x
  where p.id = x ->> 'id';
  get diagnostics v_cambiados = row_count;
  return v_cambiados;
end;
$$;

grant execute on function public.ruteando_guardar_orden(jsonb) to authenticated;

-- ============================================================
-- AUDITORIA: quien cambio que y cuando
-- ============================================================

create table if not exists public.auditoria (
  id bigserial primary key,
  tabla text not null,
  registro_id text,
  accion text not null,
  usuario text,
  antes jsonb,
  despues jsonb,
  fecha timestamptz not null default now()
);

create index if not exists auditoria_fecha_idx on public.auditoria (fecha desc);

grant select on public.auditoria to authenticated;
alter table public.auditoria enable row level security;

drop policy if exists "auditoria_admin_lectura" on public.auditoria;
create policy "auditoria_admin_lectura" on public.auditoria
  for select to authenticated
  using (public.ruteando_es_admin());

create or replace function public.ruteando_auditar()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_antes jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_despues jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
begin
  -- Reordenar la ruta no es un cambio que valga la pena registrar.
  if tg_op = 'UPDATE'
    and (v_antes - 'actualizado' - 'orden' - 'prioridad')
      = (v_despues - 'actualizado' - 'orden' - 'prioridad')
  then
    return coalesce(new, old);
  end if;

  insert into auditoria (tabla, registro_id, accion, usuario, antes, despues)
  values (
    tg_table_name,
    coalesce(v_despues, v_antes) ->> 'id',
    lower(tg_op),
    ruteando_usuario_email(),
    v_antes,
    v_despues
  );
  return coalesce(new, old);
end;
$$;

do $$
declare
  t text;
begin
  foreach t in array array[
    'pedidos', 'clientes', 'roles_usuarios', 'inventario_productos',
    'cargas_vendedor'
  ] loop
    execute format('drop trigger if exists %I on public.%I', t || '_auditoria', t);
    execute format(
      'create trigger %I after insert or update or delete on public.%I '
      'for each row execute function public.ruteando_auditar()',
      t || '_auditoria', t
    );
  end loop;
end;
$$;
