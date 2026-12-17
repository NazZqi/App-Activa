-- Pruebas del esquema: permisos (RLS), triggers y funciones.
-- Se corren con scripts/probar_sql.sh sobre un Postgres vacio.
\set ON_ERROR_STOP 1
set client_min_messages = warning;

-- Datos: un admin, un vendedor con un pedido y un producto con 20 en bodega.
insert into roles_usuarios (id, rol) values
  ('jefe@demo.cl', 'admin'),
  ('vende@demo.cl', 'repartidor'),
  ('otro@demo.cl', 'repartidor')
on conflict (id) do update set rol = excluded.rol, deshabilitado = false;
insert into auth.users (email) values ('jefe@demo.cl');
insert into pedidos (id, vendedor_email, cliente, direccion, telefono, bidones_solicitados)
  values ('p1', 'vende@demo.cl', 'Ana', 'Calle 1', '+56911111111', 2),
         ('p2', 'vende@demo.cl', 'Beto', 'Calle 2', '+56922222222', 1),
         ('p3', 'otro@demo.cl', 'Ceci', 'Calle 3', '+56933333333', 1);
insert into inventario_productos (empresa_key, id, nombre, "stockActual")
  values ('empresa', 'bidon', 'Bidon 20L', 20);

create or replace function pg_temp.como(correo text) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.email', correo, false);
  execute 'set role authenticated';
end $$;

create or replace function pg_temp.debe_fallar(sentencia text, motivo text)
returns void language plpgsql as $$
begin
  begin
    execute sentencia;
  exception when others then
    return;
  end;
  raise exception 'Deberia fallar: %', motivo;
end $$;

create or replace function pg_temp.igual(obtenido anyelement, esperado anyelement, motivo text)
returns void language plpgsql as $$
begin
  if obtenido is distinct from esperado then
    raise exception '%: se esperaba %, llego %', motivo, esperado, obtenido;
  end if;
end $$;

-- ---------- Vendedor ----------
select pg_temp.como('vende@demo.cl');

select pg_temp.igual((select count(*) from pedidos), 2::bigint,
  'el vendedor solo ve sus pedidos');

select pg_temp.debe_fallar(
  $$update pedidos set cliente = 'Otro' where id = 'p1'$$,
  'el vendedor no cambia los datos del pedido');

select pg_temp.igual(
  ruteando_guardar_orden('[{"id":"p1","orden":1,"prioridad":true},{"id":"p2","orden":0,"prioridad":false},{"id":"p3","orden":5,"prioridad":false}]'),
  2, 'el orden en lote no toca pedidos ajenos');

update pedidos set estado = 'completado', bidones = 2, precio = 5000,
  documento = 'boleta', forma_pago = 'por_cobrar', completado = now(),
  pagado = true, facturada = true
  where id = 'p1';
select pg_temp.igual((select pagado from pedidos where id = 'p1'), false,
  'una venta por cobrar queda sin pagar');
select pg_temp.igual((select facturada from pedidos where id = 'p1'), false,
  'el vendedor no marca facturas');

update pedidos set estado = 'no_entregado', motivo_no_entrega = 'No estaba',
  no_entregado = now() where id = 'p2';
select pg_temp.igual((select estado from pedidos where id = 'p2'), 'no_entregado',
  'el vendedor marca no entregado');

-- La carga del camion sale de bodega.
insert into cargas_vendedor (id, vendedor_email, fecha, producto_id, cargados)
  values ('c1', 'vende@demo.cl', current_date, 'bidon', 5);
reset role;
select pg_temp.igual((select "stockActual" from inventario_productos where id = 'bidon'),
  15, 'la carga descuenta de bodega');
select pg_temp.como('vende@demo.cl');
update cargas_vendedor set retornados = 2 where id = 'c1';
reset role;
select pg_temp.igual((select "stockActual" from inventario_productos where id = 'bidon'),
  17, 'lo retornado vuelve a bodega');
select pg_temp.como('vende@demo.cl');
select pg_temp.debe_fallar(
  $$update cargas_vendedor set cargados = 100 where id = 'c1'$$,
  'no se carga mas de lo que hay en bodega');

select pg_temp.igual((select count(*) from auditoria), 0::bigint,
  'el vendedor no lee la auditoria');
select pg_temp.debe_fallar($$select ruteando_auth_user_id('jefe@demo.cl')$$,
  'nadie desde la app busca ids de cuentas');
select pg_temp.debe_fallar(
  $$update roles_usuarios set rol = 'admin' where id = 'vende@demo.cl'$$,
  'el vendedor no se hace admin');

-- ---------- Admin ----------
reset role;
select pg_temp.como('jefe@demo.cl');

select pg_temp.igual((select count(*) from pedidos), 3::bigint, 'el admin ve todo');
update pedidos set cliente = 'Ana Maria', vendedor_email = 'otro@demo.cl'
  where id = 'p2';
select pg_temp.igual((select vendedor_email from pedidos where id = 'p2'),
  'otro@demo.cl', 'el admin reasigna');
update pedidos set pagado = true, pagado_en = now() where id = 'p1';
select pg_temp.igual((select pagado from pedidos where id = 'p1'), true,
  'el admin registra el cobro');

select ruteando_registrar_movimiento('empresa',
  '{"productoId":"bidon","productoNombre":"Bidon 20L","tipo":"Entrada","cantidad":3}');
select pg_temp.igual((select "stockActual" from inventario_productos where id = 'bidon'),
  20, 'la entrada suma');
select pg_temp.debe_fallar(
  $$select ruteando_registrar_movimiento('empresa', '{"productoId":"bidon","tipo":"Salida","cantidad":50}')$$,
  'una salida no deja stock negativo');
select ruteando_actualizar_producto('empresa',
  '{"id":"bidon","nombre":"Bidon 20L","stockActual":12}', 'Jefe', 'jefe@demo.cl');
select pg_temp.igual(
  (select count(*) from inventario_movimientos where tipo = 'Ajuste'), 1::bigint,
  'editar el stock deja un ajuste');
select ruteando_eliminar_movimiento('empresa',
  (select id from inventario_movimientos where tipo = 'Entrada' limit 1));
select pg_temp.igual((select "stockActual" from inventario_productos where id = 'bidon'),
  9, 'borrar una entrada la descuenta');

select pg_temp.igual(
  (select count(*) > 0 from auditoria where tabla = 'pedidos' and registro_id = 'p2'),
  true, 'los cambios quedan en la auditoria');
select pg_temp.igual(
  (select count(*) from auditoria where tabla = 'pedidos' and accion = 'update'
     and antes ->> 'orden' is distinct from despues ->> 'orden'
     and antes - 'orden' - 'prioridad' = despues - 'orden' - 'prioridad'),
  0::bigint, 'reordenar no llena la auditoria');

reset role;
select pg_temp.debe_fallar(
  $$update roles_usuarios set "contrasenaTemporalVisible" = 'abc123' where id = 'vende@demo.cl'$$,
  'la clave temporal no se guarda');

\echo 'Pruebas SQL: OK'
