// Opens the two engines in a browser for the tests beside this file.
//
//   CHROMIUM=/usr/bin/chromium PLAYWRIGHT=<playwright-core> node <test>.mjs
//     [--engine chromium|firefox|webkit] [--canvaskit <folder of the SDK's canvaskit>]

import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const here = dirname(fileURLToPath(import.meta.url)), frontend = join(here, '../..');
export const arg = (name, fallback) => {
  const at = process.argv.indexOf('--' + name);
  return at < 0 ? fallback : process.argv[at + 1];
};
const sdk = () => dirname(dirname(execFileSync('sh', ['-c', 'readlink -f "$(command -v flutter)"']).toString().trim()));
const TYPES = { js: 'text/javascript', mjs: 'text/javascript', wasm: 'application/wasm', html: 'text/html', json: 'application/json' };

export const open = async () => {
  const canvaskit = arg('canvaskit') ?? join(process.env.FLUTTER_ROOT ?? sdk(), 'bin/cache/flutter_web_sdk/canvaskit');
  const icons = [join(frontend, 'build/web/assets/fonts'), process.env.ICONS ?? ''].find((dir) => existsSync(join(dir, 'MaterialIcons-Regular.otf')));
  const roots = {
    src: join(here, '../src'), test: here, real: canvaskit, l10n: join(frontend, 'lib/l10n'),
    shaders: [join(frontend, 'build/web/assets/shaders'), join(process.env.ICONS ?? '', '../shaders')],
    fonts: [join(frontend, 'web/fonts'), join(frontend, 'assets/fonts'), icons ?? ''],
  };
  const server = createServer((request, response) => {
    const path = normalize(decodeURIComponent(new URL(request.url, 'http://x').pathname)).slice(1);
    if (!path) { response.setHeader('content-type', 'text/html'); response.end('<!doctype html><meta charset=utf-8><body>'); return; }
    const [root, ...rest] = path.split('/');
    const file = [roots[root] ?? []].flat().map((dir) => join(dir, ...rest)).find(existsSync);
    if (!file) { response.statusCode = 404; response.end(); return; }
    response.setHeader('content-type', TYPES[file.split('.').pop()] ?? 'application/octet-stream');
    response.end(readFileSync(file));
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  const { [arg('engine', 'chromium')]: kind } = createRequire(import.meta.url)(process.env.PLAYWRIGHT ?? 'playwright-core');
  const browser = await kind.launch(arg('engine', 'chromium') === 'chromium' ? { executablePath: process.env.CHROMIUM } : {});
  const page = await browser.newPage();
  page.on('console', (message) => { if (message.type() === 'error') console.error('page:', message.text()); });
  page.on('pageerror', (error) => console.error('page:', error.message));
  await page.goto(`http://127.0.0.1:${server.address().port}/`);
  await page.evaluate(async () => { Object.assign(window, await import('/test/pair.js')); window.pair = await load(); });
  return { page, close: async () => { await browser.close(); server.close(); } };
};

/// The app's own words in every language, without their placeholders.
export const appStrings = () => ['en', 'de', 'fr', 'es', 'nl'].flatMap((language) =>
  Object.entries(JSON.parse(readFileSync(join(frontend, `lib/l10n/app_${language}.arb`), 'utf8')))
    .filter(([key, value]) => !key.startsWith('@') && typeof value === 'string')
    .map(([, value]) => value.replace(/\{(\w+), (?:plural|select),.*$/s, '3 $1').replace(/\{(\w+)\}/g, '$1')));

/// The same numbers for the same seed.
export const random = (seed) => () => {
  seed = (seed + 0x6d2b79f5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
