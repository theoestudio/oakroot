/**
 * oakroot.twinspear.com
 *
 *   GET  /*           the Godot web build (static assets, see scripts/stage.ts)
 *   GET  /index.wasm  the engine, stored pre-gzipped (over the 25 MiB asset limit raw)
 *   GET  /music/*     streamed music, cut to the byte range asked for (src/ranged.ts)
 *   POST /api/level   one coarse, identifier-free row per finished level (src/level_row.ts)
 *   POST /api/promo   one row per tap on a "More from Twinspear" link (src/promo.ts)
 *   POST /api/arrive  the studio funnel's arrival (src/source.ts): reduces the referrer and UTM
 *                     tags to a source bucket, counts it, and answers the bucket
 *   POST /api/step    a funnel step (play, goal, tap) for that source, counted per UTC day
 *
 * The POSTs only answer the page's own origin, are limited per client address (API_LIMIT) and
 * refuse bodies over MAX_BODY. Every row carries `owner`: 1 when the request came from one of
 * Nate's addresses (src/owner.ts, looked up in the dashboard's database as STUDIO_DB), so his own
 * play doesn't count. The address itself is never stored. The studio dashboard reads the
 * `oakroot` D1 database directly.
 *
 * While UNLISTED is "true" (wrangler.jsonc vars), /robots.txt disallows everything and
 * page replies carry X-Robots-Tag: noindex, nofollow.
 */
import { parseLevelRow } from './level_row.ts';
import { checkOwner } from './owner.ts';
import { parsePromo } from './promo.ts';
import { ranged } from './ranged.ts';
import { FUNNEL_UPSERT, parseArrival, parseStep, sourceOf } from './source.ts';

interface RateLimit {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
  ASSETS: Fetcher;
  UNLISTED?: string;
  DB: D1Database;
  /** The dashboard's database (twinspear-internal), only read for `owner_ips`. */
  STUDIO_DB: D1Database;
  API_LIMIT: RateLimit;
}

const HOST = 'oakroot.twinspear.com';
const ORIGIN = `https://${HOST}`;
const MAX_BODY = 1024;

const empty = (status: number) => new Response(null, { status, headers: { 'Cache-Control': 'no-store' } });

const today = () => new Date().toISOString().slice(0, 10);

/** 1 when the request came from an owner address, else 0. Never fails the request. */
const owner = async (request: Request, env: Env) =>
  (await checkOwner(env.STUDIO_DB, request.headers.get('CF-Connecting-IP'), today())) ? 1 : 0;

/** The checks every /api/ POST shares: the parsed JSON body, or the Response refusing it. */
async function accept(request: Request, env: Env): Promise<{ body: unknown } | Response> {
  if (request.method !== 'POST') return empty(405);
  // Only the page on this origin sends rows. Not a security boundary (anyone can set the
  // header), just a filter for stray traffic; the rate limit stops a flood.
  if (request.headers.get('Origin') !== ORIGIN) return empty(403);
  const { success } = await env.API_LIMIT.limit({ key: request.headers.get('CF-Connecting-IP') ?? 'unknown' });
  if (!success) return empty(429);
  const raw = await request.text();
  if (raw.length > MAX_BODY) return empty(413);
  try {
    return { body: JSON.parse(raw) };
  } catch {
    return empty(400);
  }
}

async function level(request: Request, env: Env): Promise<Response> {
  const got = await accept(request, env);
  if (got instanceof Response) return got;
  const row = parseLevelRow(got.body);
  if (!row) return empty(400);
  await env.DB.prepare(
    'INSERT INTO levels (id, day, level, won, moves, left_m, attempt, perks, owner) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
  )
    .bind(
      crypto.randomUUID(), today(), row.level, row.won ? 1 : 0, row.moves, row.left, row.attempt, row.perks ? 1 : 0,
      await owner(request, env),
    )
    .run();
  return empty(204);
}

async function promo(request: Request, env: Env): Promise<Response> {
  const got = await accept(request, env);
  if (got instanceof Response) return got;
  const row = parsePromo(got.body);
  if (!row) return empty(400);
  await env.DB.prepare('INSERT INTO promo (id, day, target, place, owner) VALUES (?, ?, ?, ?, ?)')
    .bind(crypto.randomUUID(), today(), row.to, row.where, await owner(request, env))
    .run();
  return empty(204);
}

/**
 * The funnel's first step (docs/funnel.md in twinspear-internal): the game booted here. Only the
 * referrer's bucket is stored, and it goes back so the page can name it on each later step.
 */
async function arrive(request: Request, env: Env): Promise<Response> {
  const got = await accept(request, env);
  if (got instanceof Response) return got;
  const arrival = parseArrival(got.body);
  if (!arrival) return empty(400);
  const source = sourceOf(arrival, HOST);
  await env.DB.prepare(FUNNEL_UPSERT)
    .bind(today(), 'arrive', source.src, source.med, source.cmp, await owner(request, env))
    .run();
  return Response.json(source, { headers: { 'Cache-Control': 'no-store' } });
}

/** A later funnel step (play, goal or tap) for the source the arrival answered. */
async function step(request: Request, env: Env): Promise<Response> {
  const got = await accept(request, env);
  if (got instanceof Response) return got;
  const s = parseStep(got.body);
  if (!s) return empty(400);
  await env.DB.prepare(FUNNEL_UPSERT)
    .bind(today(), s.step, s.src, s.med, s.cmp, await owner(request, env))
    .run();
  return empty(204);
}

// The write routes answer the game, not a browser or a crawler: they get no noindex tag.
const WRITES: Record<string, (request: Request, env: Env) => Promise<Response>> = {
  '/api/level': level,
  '/api/promo': promo,
  '/api/arrive': arrive,
  '/api/step': step,
};

async function wasm(request: Request, env: Env): Promise<Response> {
  const headers = new Headers();
  const inm = request.headers.get('If-None-Match');
  if (inm) headers.set('If-None-Match', inm);

  const asset = await env.ASSETS.fetch(new URL('/index.wasm.gz', request.url), { headers });
  const etag = asset.headers.get('ETag');
  if (asset.status === 304) {
    return new Response(null, { status: 304, headers: etag ? { ETag: etag } : undefined });
  }
  if (!asset.ok) return asset;

  const replyHeaders: Record<string, string> = {
    'Content-Type': 'application/wasm',
    'Content-Encoding': 'gzip',
    'Cache-Control': 'public, max-age=0, must-revalidate',
  };
  if (etag) replyHeaders.ETag = etag;

  return new Response(asset.body, {
    // The bytes are already gzip; tell the runtime not to touch them.
    encodeBody: 'manual',
    headers: replyHeaders,
  });
}

function unlisted(env: Env): boolean {
  return env.UNLISTED === 'true';
}

function noindex(res: Response): Response {
  const out = new Response(res.body, res);
  out.headers.set('X-Robots-Tag', 'noindex, nofollow');
  return out;
}

export async function handle(request: Request, env: Env): Promise<Response> {
  const { pathname } = new URL(request.url);
  if (pathname === '/index.wasm') return await wasm(request, env);
  const write = WRITES[pathname];
  if (write) return await write(request, env);
  if (pathname.startsWith('/music/')) return ranged(request, await env.ASSETS.fetch(request));
  if (unlisted(env)) {
    if (pathname === '/robots.txt') {
      return new Response('User-agent: *\nDisallow: /\n', {
        headers: { 'Content-Type': 'text/plain; charset=utf-8' },
      });
    }
    return noindex(await env.ASSETS.fetch(request));
  }
  return await env.ASSETS.fetch(request);
}

export default {
  async fetch(request, env): Promise<Response> {
    return handle(request, env);
  },
} satisfies ExportedHandler<Env>;
