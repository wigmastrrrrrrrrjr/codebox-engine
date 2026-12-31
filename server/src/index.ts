export { MatchRoom } from './match-room';

import { handleGameBananaFeed } from './gamebanana';

interface Env {
  MATCH_ROOM: DurableObjectNamespace;
  CODEBOX_R2?: R2Bucket;
  SUPABASE_URL?: string;
  SUPABASE_ANON_KEY?: string;
  ALLOW_DEV_AUTH?: string;
}

interface AuthUser {
  userId: string;
  displayName: string;
}

const JSON_HEADERS: Record<string, string> = {
  'content-type': 'application/json; charset=utf-8',
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, content-type',
  'access-control-allow-methods': 'GET, POST, OPTIONS',
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), { status, headers: JSON_HEADERS });
}

async function authenticate(request: Request, env: Env): Promise<AuthUser | null> {
  const url = new URL(request.url);
  const authHeader = request.headers.get('Authorization') ?? '';
  const bearer = authHeader.toLowerCase().startsWith('bearer ') ? authHeader.slice(7).trim() : '';
  const token = url.searchParams.get('token') ?? bearer;

  if (env.SUPABASE_URL && env.SUPABASE_ANON_KEY) {
    if (!token) return null;
    try {
      const res = await fetch(`${env.SUPABASE_URL.replace(/\/$/, '')}/auth/v1/user`, {
        headers: {
          apikey: env.SUPABASE_ANON_KEY,
          Authorization: `Bearer ${token}`,
        },
      });
      if (!res.ok) return null;
      const user = (await res.json()) as Record<string, any>;
      if (!user || typeof user.id !== 'string') return null;
      const metaName = user.user_metadata && typeof user.user_metadata.name === 'string' ? user.user_metadata.name : '';
      const emailName = typeof user.email === 'string' ? user.email.split('@')[0] : '';
      return {
        userId: user.id,
        displayName: metaName || emailName || 'Player',
      };
    } catch (error) {
      console.error('Supabase auth verification failed', error);
      return null;
    }
  }

  // Local development only. Production must configure Supabase auth.
  if (env.ALLOW_DEV_AUTH === 'true') {
    const name = url.searchParams.get('name') || 'Player';
    return { userId: token || `dev-${crypto.randomUUID()}`, displayName: name };
  }

  return null;
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: JSON_HEADERS });
    }

    if (url.pathname === '/health') {
      return json({ ok: true, service: 'codebox-match-server', time: Date.now() });
    }

    if (url.pathname === '/mods/gamebanana/feed' && request.method === 'GET') {
      return handleGameBananaFeed(request, env, ctx);
    }

    if (url.pathname === '/match/new' && request.method === 'POST') {
      const matchId = crypto.randomUUID();
      return json({
        matchId,
        wsPath: `/ws/match/${matchId}`,
      });
    }

    const matchMatch = url.pathname.match(/^\/ws\/match\/([A-Za-z0-9_-]+)$/);
    if (matchMatch) {
      const upgrade = request.headers.get('Upgrade');
      if (!upgrade || upgrade.toLowerCase() !== 'websocket') {
        return json({ error: 'Expected WebSocket upgrade.' }, 426);
      }

      const user = await authenticate(request, env);
      if (!user) return json({ error: 'Unauthorized.' }, 401);

      const matchId = matchMatch[1];
      const id = env.MATCH_ROOM.idFromName(matchId);
      const stub = env.MATCH_ROOM.get(id);

      const headers = new Headers(request.headers);
      headers.set('x-user-id', user.userId);
      headers.set('x-display-name', user.displayName);
      const forwarded = new Request(request, { headers });
      return stub.fetch(forwarded);
    }

    return json({ error: 'Not found.' }, 404);
  },
};
