const { json, leerBody, ipDe, supabaseFetch, yaRegistrado } = require('./_supabase');

// Registros permitidos por IP en la ventana.
const MAX_INTENTOS = 5;
const VENTANA_MINUTOS = 60;

async function demasiadosIntentos(ip) {
  const desde = new Date(Date.now() - VENTANA_MINUTOS * 60 * 1000).toISOString();
  const filas = await supabaseFetch(
    `/rest/v1/registro_intentos?ip=eq.${encodeURIComponent(ip)}` +
      `&creado=gte.${encodeURIComponent(desde)}&select=id`,
    { serviceRole: true },
  );
  return Array.isArray(filas) && filas.length >= MAX_INTENTOS;
}

async function anotarIntento(ip) {
  await supabaseFetch('/rest/v1/registro_intentos', {
    method: 'POST',
    serviceRole: true,
    prefer: 'return=minimal',
    body: { ip },
  });
}

module.exports = async function handler(req, res) {
  if (req.method !== 'POST') {
    return json(res, 405, { error: 'Metodo no permitido.' });
  }

  try {
    const ip = ipDe(req);
    if (await demasiadosIntentos(ip)) {
      return json(res, 429, {
        error: 'Demasiados registros desde esta conexion. Intenta en una hora.',
      });
    }
    await anotarIntento(ip);

    const body = leerBody(req);
    const email = body.email?.toString().toLowerCase().trim();
    const password = body.password?.toString() || '';
    const name = body.name?.toString().trim() || email;
    const telefono = body.telefono?.toString().trim() || '';
    const region = body.region?.toString().trim() || '';
    const comuna = body.comuna?.toString().trim() || '';
    const direccion = body.direccion?.toString().trim() || '';

    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || password.length < 8) {
      return json(res, 400, { error: 'Email y contrasena valida son requeridos.' });
    }

    let user;
    try {
      user = await supabaseFetch('/auth/v1/admin/users', {
        method: 'POST',
        serviceRole: true,
        body: {
          email,
          password,
          email_confirm: true,
          user_metadata: { name },
        },
      });
    } catch (error) {
      if (yaRegistrado(error)) {
        return json(res, 409, { error: 'Ya existe una cuenta con ese correo.' });
      }
      throw error;
    }

    const now = new Date().toISOString();
    const merge = 'resolution=merge-duplicates,return=minimal';
    await supabaseFetch('/rest/v1/roles_usuarios?on_conflict=id', {
      method: 'POST',
      serviceRole: true,
      prefer: merge,
      body: {
        id: email,
        rol: 'repartidor',
        deshabilitado: false,
        debeCambiarContrasena: false,
        contrasenaTemporalVisible: '****',
        actualizado: now,
      },
    });

    await supabaseFetch('/rest/v1/perfiles_usuarios?on_conflict=id', {
      method: 'POST',
      serviceRole: true,
      prefer: merge,
      body: {
        id: email,
        nombre: name,
        email,
        telefono,
        region,
        comuna,
        direccion,
        actualizado: now,
      },
    });

    return json(res, 200, {
      user: {
        id: user.id,
        email: user.email,
        user_metadata: user.user_metadata || {},
      },
    });
  } catch (error) {
    return json(res, error.status || 500, {
      error: error.message || 'No se pudo registrar el usuario.',
    });
  }
};
