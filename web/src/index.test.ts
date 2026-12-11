import assert from 'node:assert/strict';
import test from 'node:test';
import { handle, type Env } from './index.ts';

function makeEnv(
  unlisted: string | undefined,
  onFetch: (input: RequestInfo | URL, init?: RequestInit) => Response | Promise<Response>,
): Env {
  return {
    UNLISTED: unlisted,
    ASSETS: {
      fetch: async (input: RequestInfo | URL, init?: RequestInit) => onFetch(input, init),
    } as unknown as Fetcher,
  };
}

test('/index.wasm serves pre-gzipped engine with wasm headers and ETag', async () => {
  let fetchedPath = '';
  const env = makeEnv('true', (input) => {
    const req = input instanceof Request ? input : new Request(input);
    fetchedPath = new URL(req.url).pathname;
    return new Response(new Uint8Array([0x1f, 0x8b, 0x08]), {
      status: 200,
      headers: { ETag: '"wasm-v1"' },
    });
  });

  const res = await handle(new Request('https://oakroot.twinspear.com/index.wasm'), env);
  assert.equal(fetchedPath, '/index.wasm.gz');
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Content-Type'), 'application/wasm');
  assert.equal(res.headers.get('Content-Encoding'), 'gzip');
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=0, must-revalidate');
  assert.equal(res.headers.get('ETag'), '"wasm-v1"');
});

test('/index.wasm forwards If-None-Match and returns 304', async () => {
  let seenInm: string | null = null;
  const env = makeEnv('true', (_input, init) => {
    seenInm = new Headers(init?.headers).get('If-None-Match');
    return new Response(null, { status: 304, headers: { ETag: '"wasm-v1"' } });
  });

  const req = new Request('https://oakroot.twinspear.com/index.wasm', {
    headers: { 'If-None-Match': '"wasm-v1"' },
  });
  const res = await handle(req, env);
  assert.equal(seenInm, '"wasm-v1"');
  assert.equal(res.status, 304);
  assert.equal(res.headers.get('ETag'), '"wasm-v1"');
});

test('UNLISTED=true serves disallow robots.txt and sets X-Robots-Tag on pages', async () => {
  const env = makeEnv('true', () => new Response('<html></html>', { status: 200, headers: { 'Content-Type': 'text/html' } }));

  const robots = await handle(new Request('https://oakroot.twinspear.com/robots.txt'), env);
  assert.equal(robots.status, 200);
  assert.equal(await robots.text(), 'User-agent: *\nDisallow: /\n');

  for (const path of ['/', '/index.html']) {
    const page = await handle(new Request(`https://oakroot.twinspear.com${path}`), env);
    assert.equal(page.status, 200);
    assert.equal(page.headers.get('X-Robots-Tag'), 'noindex, nofollow');
  }
});

test('UNLISTED=false passes pages and robots.txt through without X-Robots-Tag', async () => {
  const seen: string[] = [];
  const env = makeEnv('false', (input) => {
    const req = input instanceof Request ? input : new Request(input);
    seen.push(new URL(req.url).pathname);
    return new Response('ok', { status: 200 });
  });

  const page = await handle(new Request('https://oakroot.twinspear.com/'), env);
  assert.equal(page.status, 200);
  assert.equal(page.headers.get('X-Robots-Tag'), null);

  const robots = await handle(new Request('https://oakroot.twinspear.com/robots.txt'), env);
  assert.equal(robots.status, 200);
  assert.deepEqual(seen, ['/', '/robots.txt']);
});
