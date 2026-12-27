// Puts the engine together into web/engine.js, the one file the page loads:
//
//   node web_engine/build.mjs [--check]
//
// Run it after changing anything in web_engine/src and commit web/engine.js, as
// with every other made file here; the web build only copies it, so building
// mitlist needs no Node. --check says whether the file belongs to the sources
// (test/web/engine_test.dart asks the same).
//
// It needs esbuild: ESBUILD, else the landing page's, else the one npx gets.

import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url)), out = join(here, '../web/engine.js');
const hash = createHash('sha256');
for (const name of readdirSync(join(here, 'src')).sort()) hash.update(name).update(readFileSync(join(here, 'src', name)));
const mark = `// Made by web_engine/build.mjs from sources ${hash.digest('hex').slice(0, 16)}.`;

if (process.argv.includes('--check')) {
  if (readFileSync(out, 'utf8').startsWith(mark)) process.exit(0);
  console.error('web/engine.js is older than web_engine/src: run node web_engine/build.mjs');
  process.exit(1);
}
const own = join(here, '../../landing/node_modules/.bin/esbuild');
const [command, ...first] = process.env.ESBUILD ? [process.env.ESBUILD] : existsSync(own) ? [own] : ['npx', '--yes', 'esbuild@0.27.7'];
const code = execFileSync(command, [
  ...first, join(here, 'src/page.js'), '--bundle', '--minify', '--format=iife',
  // Safari 16.4 and Chrome and Firefox of the same year; older ones get CanvasKit.
  '--target=es2022', '--legal-comments=none', '--charset=utf8',
], { maxBuffer: 1 << 24 }).toString();
writeFileSync(out, mark + '\n' + code);
console.log(`web/engine.js: ${(code.length / 1000).toFixed(1)} KB`);
