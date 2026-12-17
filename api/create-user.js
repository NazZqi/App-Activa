const {
  json,
  leerBody,
  supabaseFetch,
  usuarioDeSesion,
  rolDe,
  idDeUsuario,
  yaRegistrado,
} = require('./_supabase');

module.exports = async function handler(req, res) {
  if (req.method !== 'POST') {
    return json(res, 405, { error: 'Metodo no permitido.' });
  }

  try {
    const caller = await usuarioDeSesion(req);
    const rolCaller = await rolDe(caller.email);
    if (!rolCaller || rolCaller.rol !== 'admin' || rolCaller.deshabilitado === true) {
      return json(res, 403, { error: 'Solo un administrador puede crear usuarios.' });
    }

    const body = leerBody(req);
    const email = body.email?.toString().toLowerCase().trim();
    const password = body.password?.toString() || '';
    const name = body.name?.toString().trim() || email;
    if (!email || password.length < 8) {
      return json(res, 400, { error: 'Email y contrasena valida son requeridos.' });
    }

    const payload = {
      email,
      password,
      email_confirm: true,
      user_metadata: { name },
    };

    let user;
    try {
      user = await supabaseFetch('/auth/v1/admin/users', {
        method: 'POST',
        serviceRole: true,
        body: payload,
      });
    } catch (error) {
      if (!yaRegistrado(error)) throw error;

      // La cuenta ya existe: solo se le reasigna la clave si es de un
      // repartidor. Asi un admin no puede tomar la cuenta de otro admin.
      const rolDestino = await rolDe(email);
      if (rolDestino && rolDestino.rol !== 'repartidor') {
        return json(res, 409, {
          error: 'Ese correo pertenece a un administrador y no se puede modificar.',
        });
      }
      const id = await idDeUsuario(email);
      if (!id) throw error;
      user = await supabaseFetch(`/auth/v1/admin/users/${id}`, {
        method: 'PUT',
        serviceRole: true,
        body: payload,
      });
    }

    return json(res, 200, {
      user: {
        id: user.id,
        email: user.email,
        user_metadata: user.user_metadata || {},
      },
    });
  } catch (error) {
    return json(res, error.status || 500, {
      error: error.message || 'No se pudo crear el usuario.',
    });
  }
};
