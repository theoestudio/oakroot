/**
 * oakroot.twinspear.com
 *
 *   GET  /*           the Godot web build (static assets, see scripts/stage.ts)
 *   GET  /index.wasm  the engine, stored pre-gzipped (over the 25 MiB asset limit raw)
 *   GET  /music/*     streamed music, cut to the byte range asked for (src/ranged.ts)
 *
 * While UNLISTED is "true" (wrangler.jsonc vars), /robots.txt disallows everything and
 * page replies carry X-Robots-Tag: noindex, nofollow.
 */
import { ranged } from './ranged.ts';

export interface Env {
  ASSETS: Fetcher;
  UNLISTED?: string;
}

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
