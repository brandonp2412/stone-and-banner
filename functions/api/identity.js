// Keeps the friend identity secret in a first-party, HttpOnly cookie.
// Safari deletes script-written storage (localStorage, IndexedDB) after seven
// days without a visit, which used to give returning players a new identity
// and lose their friends. Cookies set by the server are not part of that
// purge, so the page can get its secret back and restore its encrypted
// profile backup. Nothing is stored here; the cookie only goes to this path.
const SECRET = /^[a-f0-9]{64}$/;
const NAME = 'stone_identity';
const MAX_AGE = 400 * 24 * 3600; // The longest lifetime Chrome allows.

const cookie = (value, maxAge) =>
  `${NAME}=${value}; Max-Age=${maxAge}; Path=/api/identity; Secure; HttpOnly; SameSite=Strict`;

const json = (body, status = 200, extra = {}) => new Response(JSON.stringify(body), {
  status,
  headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...extra},
});

function stored(request) {
  for (const part of (request.headers.get('Cookie') || '').split(';')) {
    const [key, value] = part.trim().split('=');
    if (key === NAME && SECRET.test(value || '')) return value;
  }
  return null;
}

// Only this site's own pages may read or replace the identity.
function sameOrigin(request) {
  const origin = request.headers.get('Origin');
  const site = request.headers.get('Sec-Fetch-Site');
  if (site && site !== 'same-origin') return false;
  return !origin || origin === new URL(request.url).origin;
}

export async function onRequestGet({request}) {
  if (!sameOrigin(request)) return json({error: 'Forbidden'}, 403);
  const secret = stored(request);
  if (!secret) return json({error: 'No saved identity'}, 404);
  return json({secret}, 200, {'Set-Cookie': cookie(secret, MAX_AGE)});
}

export async function onRequestPost({request}) {
  if (!sameOrigin(request)) return json({error: 'Forbidden'}, 403);
  let secret;
  try {
    const raw = await request.text();
    if (raw.length > 200) return json({error: 'Payload too large'}, 413);
    secret = JSON.parse(raw).secret;
  } catch (_) {
    return json({error: 'Invalid request'}, 400);
  }
  if (typeof secret !== 'string' || !SECRET.test(secret)) return json({error: 'Invalid identity'}, 400);
  return json({ok: true}, 200, {'Set-Cookie': cookie(secret, MAX_AGE)});
}
