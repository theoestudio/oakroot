import assert from 'node:assert/strict';
import test from 'node:test';
import { handle, type Env } from './index.ts';

function makeDb(queries: Array<{ sql: string; args: unknown[] }>, ownerIps: string[] = []): D1Database {
  return {
    prepare(sql: string) {
      return {
        bind(...args: unknown[]) {
          return {
            async run() {
              queries.push({ sql, args });
              return { success: true };
            },
            async all() {
              if (sql.includes('owner_ips')) {
                return { results: ownerIps.map((ip) => ({ ip })) };
              }
              return { results: [] };
            },
          };
        },
        async all() {
          if (sql.includes('owner_ips')) {
            return { results: ownerIps.map((ip) => ({ ip })) };
          }
          return { results: [] };
        },
      };
    },
  } as unknown as D1Database;
}

function makeEnv(
  unlisted: string | undefined,
  onFetch: (input: RequestInfo | URL, init?: RequestInit) => Response | Promise<Response>,
  opts: {
    queries?: Array<{ sql: string; args: unknown[] }>;
    ownerIps?: string[];
    rateOk?: boolean;
  } = {},
): Env {
  const queries = opts.queries ?? [];
  return {
    UNLISTED: unlisted,
    ASSETS: {
      fetch: async (input: RequestInfo | URL, init?: RequestInit) => onFetch(input, init),
    } as unknown as Fetcher,
    DB: makeDb(queries),
    STUDIO_DB: makeDb([], opts.ownerIps ?? []),
    API_LIMIT: {
      limit: async () => ({ success: opts.rateOk ?? true }),
    },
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

const ORIGIN = 'https://oakroot.twinspear.com';

test('/api/* enforces method, origin, rate limit and body validation', async () => {
  const env = makeEnv('true', () => new Response('ok'));
  for (const path of ['/api/arrive', '/api/step', '/api/level', '/api/promo']) {
    const getRes = await handle(new Request(`${ORIGIN}${path}`), env);
    assert.equal(getRes.status, 405, `GET ${path}`);

    const noOrigin = await handle(
      new Request(`${ORIGIN}${path}`, { method: 'POST', body: '{}' }),
      env,
    );
    assert.equal(noOrigin.status, 403, `missing origin ${path}`);

    const badBody = await handle(
      new Request(`${ORIGIN}${path}`, {
        method: 'POST',
        headers: { Origin: ORIGIN, 'Content-Type': 'application/json' },
        body: '{}',
      }),
      env,
    );
    assert.equal(badBody.status, 400, `bad body ${path}`);
  }

  const limitedEnv = makeEnv('true', () => new Response('ok'), { rateOk: false });
  const rateRes = await handle(
    new Request(`${ORIGIN}/api/arrive`, {
      method: 'POST',
      headers: { Origin: ORIGIN, 'Content-Type': 'application/json' },
      body: JSON.stringify({ ref: '', utm_source: '', utm_medium: '', utm_campaign: '' }),
    }),
    limitedEnv,
  );
  assert.equal(rateRes.status, 429);
});

test('/api/arrive, /api/step, /api/level and /api/promo write rows with owner flag', async () => {
  const queries: Array<{ sql: string; args: unknown[] }> = [];
  const env = makeEnv('true', () => new Response('ok'), {
    queries,
    ownerIps: ['203.0.113.9'],
  });

  const arriveRes = await handle(
    new Request(`${ORIGIN}/api/arrive`, {
      method: 'POST',
      headers: { Origin: ORIGIN, 'Content-Type': 'application/json', 'CF-Connecting-IP': '198.51.100.4' },
      body: JSON.stringify({ ref: 'reddit.com', utm_source: '', utm_medium: '', utm_campaign: '' }),
    }),
    env,
  );
  assert.equal(arriveRes.status, 200);
  assert.deepEqual(await arriveRes.json(), { src: 'reddit', med: '', cmp: '' });
  assert.match(queries[0].sql, /INSERT INTO funnel/);
  assert.deepEqual(queries[0].args.slice(1), ['arrive', 'reddit', '', '', 0]);

  const stepRes = await handle(
    new Request(`${ORIGIN}/api/step`, {
      method: 'POST',
      headers: { Origin: ORIGIN, 'Content-Type': 'application/json', 'CF-Connecting-IP': '203.0.113.9' },
      body: JSON.stringify({ step: 'play', src: 'reddit', med: '', cmp: '' }),
    }),
    env,
  );
  assert.equal(stepRes.status, 204);
  assert.deepEqual(queries[1].args.slice(1), ['play', 'reddit', '', '', 1]);

  const levelRes = await handle(
    new Request(`${ORIGIN}/api/level`, {
      method: 'POST',
      headers: { Origin: ORIGIN, 'Content-Type': 'application/json', 'CF-Connecting-IP': '203.0.113.9' },
      body: JSON.stringify({ level: 3, won: true, moves: 20, left: 4, attempt: 1, perks: false }),
    }),
    env,
  );
  assert.equal(levelRes.status, 204);
  assert.match(queries[2].sql, /INSERT INTO levels/);
  assert.deepEqual(queries[2].args.slice(2), [3, 1, 20, 4, 1, 0, 1]);

  const promoRes = await handle(
    new Request(`${ORIGIN}/api/promo`, {
      method: 'POST',
      headers: { Origin: ORIGIN, 'Content-Type': 'application/json', 'CF-Connecting-IP': '198.51.100.4' },
      body: JSON.stringify({ to: 'oddseed', where: 'menu' }),
    }),
    env,
  );
  assert.equal(promoRes.status, 204);
  assert.match(queries[3].sql, /INSERT INTO promo/);
  assert.deepEqual(queries[3].args.slice(2), ['oddseed', 'menu', 0]);
});
