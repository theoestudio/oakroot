/**
 * Copies the Godot export (../build/web, from `make export`) into public/ for Workers static
 * assets, swapping index.wasm for a gzipped index.wasm.gz, and adds long audio folders
 * (web/ambient/, web/music/) beside it when present. Files in web/static/ (the share card
 * og.png, favicon.svg) are copied to the site root.
 */
import { cpSync, existsSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { basename, join } from 'node:path';
import { constants, gzipSync } from 'node:zlib';

const MAX_ASSET_BYTES = 25 * 1024 * 1024;

const src = new URL('../../build/web/', import.meta.url).pathname;
const out = new URL('../public/', import.meta.url).pathname;
const ambient = new URL('../ambient/', import.meta.url).pathname;
const music = new URL('../music/', import.meta.url).pathname;
const statics = new URL('../static/', import.meta.url).pathname;

if (!existsSync(join(src, 'index.html')) || !existsSync(join(src, 'index.wasm'))) {
  throw new Error(`no web export at ${src}; run \`make export\` from the repo root first`);
}

rmSync(out, { recursive: true, force: true });
cpSync(src, out, {
  recursive: true,
  filter: (p) => !p.endsWith('.import'),
});

rmSync(join(out, 'index.wasm'));
const wasm = readFileSync(join(src, 'index.wasm'));
const wasmGzPath = join(out, 'index.wasm.gz');
writeFileSync(wasmGzPath, gzipSync(wasm, { level: constants.Z_BEST_COMPRESSION }));

for (const assetName of ['index.wasm.gz', 'index.pck']) {
  const assetPath = join(out, assetName);
  if (existsSync(assetPath)) {
    const bytes = statSync(assetPath).size;
    if (bytes >= MAX_ASSET_BYTES) {
      throw new Error(`${assetName} is ${(bytes / 1048576).toFixed(1)} MiB, exceeding Workers 25 MiB asset limit`);
    }
  }
}

const skipHidden = (p: string) => p === ambient || p === music || !basename(p).startsWith('.');
if (existsSync(ambient)) cpSync(ambient, join(out, 'ambient'), { recursive: true, filter: skipHidden });
if (existsSync(music)) cpSync(music, join(out, 'music'), { recursive: true, filter: skipHidden });
if (existsSync(statics)) cpSync(statics, out, { recursive: true, filter: (p) => p === statics || !basename(p).startsWith('.') });

const forever = '  Cache-Control: public, max-age=31536000, immutable\n';
writeFileSync(join(out, '_headers'), `/ambient/*\n${forever}/music/*\n${forever}`);

const mb = (p: string) => (statSync(p).size / 1048576).toFixed(1);
console.log(`staged ${out}: index.wasm ${mb(join(src, 'index.wasm'))} MB -> index.wasm.gz ${mb(wasmGzPath)} MB`);
