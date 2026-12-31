export const FNF_GAME_ID = 8694;
export const FNF_GAME_NAME = "Friday Night Funkin'";
const UPSTREAM_BASE = 'https://gamebanana.com/apiv11';
const CACHE_TTL_SECONDS = 600;
const USER_AGENT = 'CodeboxEngine/2.2.0';

interface EnvLike {
  CODEBOX_R2?: R2Bucket;
}

export interface SlimMod {
  id: number;
  name: string;
  profileUrl: string;
  version: string | null;
  hasFiles: boolean;
  tags: string[];
  rootCategory: { name: string; profileUrl: string; iconUrl?: string } | null;
  previewImages: Array<{
    type: string;
    caption: string;
    baseUrl: string;
    file: string;
    file220?: string;
    file530?: string;
  }>;
  views: number;
  likes: number;
  dateAdded: number;
  dateModified: number;
}

/**
 * The GameBanana feed is scoped to game 8694 (Friday Night Funkin'), but we
 * still validate every record before returning it to the game. This prevents
 * non-FNF submissions, non-Mod models, or malformed entries from leaking into
 * the Codebox mod browser.
 */
export function isFridayNightFunkinMod(record: any): boolean {
  if (!record || record._sModelName !== 'Mod') return false;

  const profileUrl = typeof record._sProfileUrl === 'string' ? record._sProfileUrl : '';
  if (!/^https:\/\/gamebanana\.com\/mods\/\d+/i.test(profileUrl)) return false;

  const game = record._aGame;
  if (game && (typeof game._idRow === 'number' || typeof game._idRow === 'string')) {
    if (String(game._idRow) !== String(FNF_GAME_ID)) return false;
  }
  if (game && typeof game._sName === 'string' && !/friday night funkin/i.test(game._sName)) {
    if (!game._idRow || String(game._idRow) !== String(FNF_GAME_ID)) return false;
  }

  return true;
}

export function filterFnfMods(records: any[]): any[] {
  if (!Array.isArray(records)) return [];
  return records.filter(isFridayNightFunkinMod);
}

export function toSlimMod(record: any): SlimMod {
  const images = Array.isArray(record?._aPreviewMedia?._aImages) ? record._aPreviewMedia._aImages : [];
  const category = record?._aRootCategory;
  return {
    id: Number(record._idRow),
    name: String(record._sName ?? ''),
    profileUrl: String(record._sProfileUrl ?? ''),
    version: record._sVersion ?? null,
    hasFiles: Boolean(record._bHasFiles),
    tags: Array.isArray(record._aTags) ? record._aTags.filter((tag: unknown) => typeof tag === 'string') : [],
    rootCategory: category
      ? {
          name: String(category._sName ?? ''),
          profileUrl: String(category._sProfileUrl ?? ''),
          iconUrl: category._sIconUrl ?? undefined,
        }
      : null,
    previewImages: images.slice(0, 3).map((img: any) => ({
      type: String(img._sType ?? ''),
      caption: String(img._sCaption ?? ''),
      baseUrl: String(img._sBaseUrl ?? ''),
      file: String(img._sFile ?? ''),
      file220: img._sFile220,
      file530: img._sFile530,
    })),
    views: Number(record._nViewCount ?? 0),
    likes: Number(record._nLikeCount ?? 0),
    dateAdded: Number(record._tsDateAdded ?? 0),
    dateModified: Number(record._tsDateModified ?? 0),
  };
}

function jsonResponse(data: unknown, status = 200, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'access-control-allow-origin': '*',
      ...extraHeaders,
    },
  });
}

function clampPage(value: string | null): number {
  const parsed = value ? Number.parseInt(value, 10) : 1;
  if (!Number.isFinite(parsed) || parsed < 1) return 1;
  return Math.min(parsed, 1000);
}

export async function handleGameBananaFeed(request: Request, env: EnvLike, ctx?: ExecutionContext): Promise<Response> {
  const url = new URL(request.url);
  const page = clampPage(url.searchParams.get('page'));
  const rawSearch = (url.searchParams.get('search') ?? '').trim().slice(0, 80);
  const sort = (url.searchParams.get('sort') ?? 'default').replace(/[^a-zA-Z0-9_]/g, '') || 'default';

  const upstreamUrl = new URL(`${UPSTREAM_BASE}/Game/${FNF_GAME_ID}/Subfeed`);
  upstreamUrl.searchParams.set('_nPage', String(page));
  upstreamUrl.searchParams.set('_sSort', sort);
  if (rawSearch) upstreamUrl.searchParams.set('_sName', rawSearch);
  // Keep the same cache key as the upstream URL, but normalize away noise.
  const cacheUrl = new URL(url.toString());
  cacheUrl.searchParams.set('page', String(page));
  cacheUrl.searchParams.set('sort', sort);
  if (rawSearch) cacheUrl.searchParams.set('search', rawSearch);
  else cacheUrl.searchParams.delete('search');

  const cache = (caches as unknown as { default?: Cache }).default;
  const cacheKey = new Request(cacheUrl.toString(), { method: 'GET' });
  if (cache) {
    const cached = await cache.match(cacheKey);
    if (cached) return cached;
  }

  let upstream: Response;
  try {
    upstream = await fetch(upstreamUrl.toString(), {
      headers: {
        'User-Agent': USER_AGENT,
        Accept: 'application/json',
      },
      cf: { cacheTtl: CACHE_TTL_SECONDS, cacheEverything: true },
    } as RequestInit);
  } catch (error) {
    console.error('GameBanana feed fetch failed', error);
    return jsonResponse({ error: 'GameBanana request failed.' }, 502);
  }

  if (upstream.status === 429 || upstream.status === 1015) {
    return jsonResponse(
      { error: 'GameBanana rate limit reached. Try again shortly.' },
      429,
      { 'retry-after': upstream.headers.get('retry-after') ?? '60' },
    );
  }
  if (!upstream.ok) {
    return jsonResponse({ error: `GameBanana returned HTTP ${upstream.status}.` }, 502);
  }

  let upstreamData: any;
  try {
    upstreamData = await upstream.json();
  } catch {
    return jsonResponse({ error: 'GameBanana returned invalid JSON.' }, 502);
  }

  const records = Array.isArray(upstreamData?._aRecords) ? filterFnfMods(upstreamData._aRecords).map(toSlimMod) : [];
  const payload = {
    gameId: FNF_GAME_ID,
    gameName: FNF_GAME_NAME,
    page,
    search: rawSearch || null,
    metadata: {
      ...(upstreamData?._aMetadata ?? {}),
      filteredCount: records.length,
    },
    records,
  };

  const response = jsonResponse(payload, 200, {
    'cache-control': `public, max-age=${CACHE_TTL_SECONDS}`,
  });

  if (cache && ctx) {
    ctx.waitUntil(cache.put(cacheKey, response.clone()));
  }
  return response;
}
