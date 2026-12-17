// Ayudas compartidas por las funciones de Vercel. El "_" del nombre evita que
// Vercel lo publique como ruta.

const SUPABASE_URL = (
  process.env.SUPABASE_URL || 'https://zexfyjefmomuaoamwycw.supabase.co'
).replace(/\/+$/, '');
const SUPABASE_ANON_KEY =
  process.env.SUPABASE_ANON_KEY || 'sb_publishable_rrx6nMypqyFpVYw76O7rhg_zmj4Uj8o';

function json(res, status, body) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json');
  res.end(JSON.stringify(body));
}

function leerBody(req) {
  if (typeof req.body === 'string') return JSON.parse(req.body || '{}');
  return req.body || {};
}

function tokenDe(req) {
  const authorization = req.headers.authorization || '';
  return authorization.replace(/^Bearer\s+/i, '').trim();
}

/// IP de quien llama, para limitar intentos.
function ipDe(req) {
  const reenviada = req.headers['x-forwarded-for'] || '';
  return (
    reenviada.split(',')[0].trim() ||
    req.headers['x-real-ip'] ||
    req.socket?.remoteAddress ||
    'desconocida'
  );
}

async function supabaseFetch(
  path,
  { method = 'GET', token, body, serviceRole = false, prefer } = {},
) {
  const key = serviceRole ? process.env.SUPABASE_SERVICE_ROLE_KEY : SUPABASE_ANON_KEY;
  if (!key) {
    throw new Error('SUPABASE_SERVICE_ROLE_KEY no configurada en Vercel.');
  }

  const response = await fetch(`${SUPABASE_URL}${path}`, {
    method,
    headers: {
      apikey: key,
      Authorization: `Bearer ${token || key}`,
      'Content-Type': 'application/json',
      Accept: 'application/json',
      ...(prefer ? { Prefer: prefer } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });

  const text = await response.text();
  let data = {};
  try {
    data = text ? JSON.parse(text) : {};
  } catch (_) {
    data = { message: text };
  }
  if (!response.ok) {
    const message = data.msg || data.message || data.error_description || text;
    const error = new Error(message || `Supabase error ${response.status}`);
    error.status = response.status;
    error.code = data.error_code || data.code;
    error.data = data;
    throw error;
  }

  return data;
}

/// Usuario de la sesion; lanza 401 si el token no sirve.
async function usuarioDeSesion(req) {
  const token = tokenDe(req);
  if (!token) {
    const error = new Error('Sesion requerida.');
    error.status = 401;
    throw error;
  }
  const usuario = await supabaseFetch('/auth/v1/user', { token });
  const email = usuario.email?.toLowerCase().trim();
  if (!email) {
    const error = new Error('Sesion invalida.');
    error.status = 401;
    throw error;
  }
  return { ...usuario, email };
}

async function rolDe(email) {
  const filas = await supabaseFetch(
    `/rest/v1/roles_usuarios?id=eq.${encodeURIComponent(email)}&select=rol,deshabilitado`,
    { serviceRole: true },
  );
  return Array.isArray(filas) ? filas[0] || null : null;
}

/// Id de la cuenta con ese correo, sin listar a todos los usuarios.
async function idDeUsuario(email) {
  const id = await supabaseFetch('/rest/v1/rpc/ruteando_auth_user_id', {
    method: 'POST',
    serviceRole: true,
    body: { correo: email },
  });
  return typeof id === 'string' && id ? id : null;
}

function yaRegistrado(error) {
  return (
    error.status === 422 ||
    error.code === 'email_exists' ||
    /already (been )?registered/i.test(error.message || '')
  );
}

module.exports = {
  SUPABASE_URL,
  json,
  leerBody,
  ipDe,
  supabaseFetch,
  usuarioDeSesion,
  rolDe,
  idDeUsuario,
  yaRegistrado,
};
