const { json, supabaseFetch, usuarioDeSesion } = require('./_supabase');

module.exports = async function handler(req, res) {
  if (req.method !== 'POST') {
    return json(res, 405, { error: 'Metodo no permitido.' });
  }

  try {
    const { email } = await usuarioDeSesion(req);

    // Solo se quita el aviso: el rol y la deshabilitacion no los decide el usuario.
    await supabaseFetch(`/rest/v1/roles_usuarios?id=eq.${encodeURIComponent(email)}`, {
      method: 'PATCH',
      serviceRole: true,
      prefer: 'return=minimal',
      body: {
        debeCambiarContrasena: false,
        contrasenaTemporalVisible: '****',
        actualizado: new Date().toISOString(),
      },
    });

    return json(res, 200, { ok: true });
  } catch (error) {
    return json(res, error.status || 500, {
      error: error.message || 'No se pudo marcar la contrasena como cambiada.',
    });
  }
};
