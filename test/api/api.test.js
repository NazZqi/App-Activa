// Pruebas de las funciones de Vercel con un Supabase simulado.
// Correr: node --test test/api/
const test = require('node:test');
const assert = require('node:assert/strict');

process.env.SUPABASE_SERVICE_ROLE_KEY = 'service-de-prueba';

/// Reemplaza fetch: [rutas] recibe (metodo, ruta, body) y devuelve
/// [estado, cuerpo]. Guarda las llamadas para revisarlas.
function simularSupabase(rutas) {
  const llamadas = [];
  global.fetch = async (url, opciones = {}) => {
    const ruta = url.replace(/^https?:\/\/[^/]+/, '');
    const metodo = opciones.method || 'GET';
    const body = opciones.body ? JSON.parse(opciones.body) : undefined;
    llamadas.push({ metodo, ruta, body, headers: opciones.headers });
    const [estado, cuerpo] = rutas(metodo, ruta, body) || [404, { message: 'sin ruta' }];
    return {
      ok: estado >= 200 && estado < 300,
      status: estado,
      text: async () => (cuerpo === undefined ? '' : JSON.stringify(cuerpo)),
    };
  };
  return llamadas;
}

function llamar(handler, { body = {}, token, ip = '1.1.1.1', method = 'POST' } = {}) {
  return new Promise((resolve) => {
    const req = {
      method,
      body,
      headers: {
        ...(token ? { authorization: `Bearer ${token}` } : {}),
        'x-forwarded-for': ip,
      },
    };
    const res = {
      statusCode: 200,
      setHeader() {},
      end(texto) {
        resolve({ status: this.statusCode, body: JSON.parse(texto) });
      },
    };
    handler(req, res);
  });
}

function cargar(nombre) {
  delete require.cache[require.resolve(`../../api/${nombre}`)];
  delete require.cache[require.resolve('../../api/_supabase')];
  return require(`../../api/${nombre}`);
}

test('create-user exige un administrador', async () => {
  simularSupabase((metodo, ruta) => {
    if (ruta === '/auth/v1/user') return [200, { email: 'vende@demo.cl' }];
    if (ruta.startsWith('/rest/v1/roles_usuarios')) return [200, [{ rol: 'repartidor' }]];
  });
  const r = await llamar(cargar('create-user'), {
    token: 't',
    body: { email: 'x@demo.cl', password: '12345678' },
  });
  assert.equal(r.status, 403);
});

test('create-user no pisa la cuenta de otro administrador', async () => {
  const llamadas = simularSupabase((metodo, ruta) => {
    if (ruta === '/auth/v1/user') return [200, { email: 'jefe@demo.cl' }];
    if (ruta.includes('roles_usuarios?id=eq.jefe')) return [200, [{ rol: 'admin' }]];
    if (ruta.includes('roles_usuarios?id=eq.otro')) return [200, [{ rol: 'admin' }]];
    if (metodo === 'POST' && ruta === '/auth/v1/admin/users') {
      return [422, { error_code: 'email_exists', msg: 'already registered' }];
    }
  });
  const r = await llamar(cargar('create-user'), {
    token: 't',
    body: { email: 'otro@demo.cl', password: '12345678' },
  });
  assert.equal(r.status, 409);
  assert.ok(!llamadas.some((l) => l.metodo === 'PUT'));
});

test('create-user reasigna la clave de un repartidor existente', async () => {
  const llamadas = simularSupabase((metodo, ruta) => {
    if (ruta === '/auth/v1/user') return [200, { email: 'jefe@demo.cl' }];
    if (ruta.includes('roles_usuarios?id=eq.jefe')) return [200, [{ rol: 'admin' }]];
    if (ruta.includes('roles_usuarios?id=eq.vende')) return [200, [{ rol: 'repartidor' }]];
    if (metodo === 'POST' && ruta === '/auth/v1/admin/users') return [422, { msg: 'already registered' }];
    if (ruta === '/rest/v1/rpc/ruteando_auth_user_id') return [200, 'uuid-1'];
    if (metodo === 'PUT' && ruta === '/auth/v1/admin/users/uuid-1') {
      return [200, { id: 'uuid-1', email: 'vende@demo.cl' }];
    }
  });
  const r = await llamar(cargar('create-user'), {
    token: 't',
    body: { email: 'vende@demo.cl', password: '12345678' },
  });
  assert.equal(r.status, 200);
  assert.equal(r.body.user.id, 'uuid-1');
  // Ya no se listan todos los usuarios para buscar uno.
  assert.ok(!llamadas.some((l) => l.ruta.includes('per_page')));
});

test('register-user limita los registros por IP', async () => {
  const llamadas = simularSupabase((metodo, ruta) => {
    if (metodo === 'GET' && ruta.startsWith('/rest/v1/registro_intentos')) {
      return [200, [1, 2, 3, 4, 5].map((id) => ({ id }))];
    }
  });
  const r = await llamar(cargar('register-user'), {
    body: { email: 'nuevo@demo.cl', password: '12345678' },
  });
  assert.equal(r.status, 429);
  assert.ok(!llamadas.some((l) => l.ruta === '/auth/v1/admin/users'));
});

test('register-user crea al repartidor sin guardar claves', async () => {
  const llamadas = simularSupabase((metodo, ruta) => {
    if (ruta.startsWith('/rest/v1/registro_intentos')) return [metodo === 'GET' ? 200 : 201, []];
    if (ruta === '/auth/v1/admin/users') return [200, { id: 'u2', email: 'nuevo@demo.cl' }];
    if (ruta.startsWith('/rest/v1/roles_usuarios') || ruta.startsWith('/rest/v1/perfiles_usuarios')) {
      return [201, undefined];
    }
  });
  const r = await llamar(cargar('register-user'), {
    body: { email: 'Nuevo@Demo.cl', password: '12345678', name: 'Nuevo' },
  });
  assert.equal(r.status, 200);
  const rol = llamadas.find((l) => l.ruta.startsWith('/rest/v1/roles_usuarios'));
  assert.equal(rol.body.rol, 'repartidor');
  assert.equal(rol.body.contrasenaTemporalVisible, '****');
  assert.equal(rol.body.id, 'nuevo@demo.cl');
});

test('register-user responde 409 si el correo ya existe', async () => {
  simularSupabase((metodo, ruta) => {
    if (ruta.startsWith('/rest/v1/registro_intentos')) return [metodo === 'GET' ? 200 : 201, []];
    if (ruta === '/auth/v1/admin/users') return [422, { error_code: 'email_exists' }];
  });
  const r = await llamar(cargar('register-user'), {
    body: { email: 'ya@demo.cl', password: '12345678' },
  });
  assert.equal(r.status, 409);
});

test('mark-password-changed exige sesion', async () => {
  simularSupabase(() => undefined);
  const r = await llamar(cargar('mark-password-changed'));
  assert.equal(r.status, 401);
});
