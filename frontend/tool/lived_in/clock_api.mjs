// Builds the server with a clock that can be moved and jobs that run when told
// to, the way backend/internal/storm does (its sources are read from there, so
// there is one copy). No source file changes.
//
//   node tool/lived_in/clock_api.mjs <folder for the binary>
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const src = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../backend');
const out = path.resolve(process.argv[2]);
fs.mkdirSync(out, { recursive: true });
const storm = fs.readFileSync(path.join(src, 'internal/storm/build_test.go'), 'utf8');
const source = (name) => storm.match(new RegExp('const ' + name + ' = `([\\s\\S]*?)`'))[1];

const root = path.join(out, 'goroot');
if (!fs.existsSync(root)) {
  fs.symlinkSync(execFileSync('go', ['env', 'GOROOT'], { cwd: src, encoding: 'utf8' }).trim(), root);
}
const overlay = {};
const put = (target, content) => {
  overlay[target] = path.join(out, Object.keys(overlay).length + '_' + path.basename(target));
  fs.writeFileSync(overlay[target], content);
};
const patch = (target, ...swaps) => {
  let text = fs.readFileSync(target, 'utf8');
  for (let i = 0; i < swaps.length; i += 2) {
    if (!text.includes(swaps[i])) throw new Error(target + ' has no ' + JSON.stringify(swaps[i]));
    text = text.split(swaps[i]).join(swaps[i + 1]);
  }
  put(target, text);
};
patch(path.join(root, 'src/time/time.go'),
  'import (\n', 'import (\n\t"sync/atomic"\n',
  'runtimeNano()-startNano', 'runtimeNano()+StormShift.Load()-startNano',
  '\tsec, nsec, mono := runtimeNow()\n', '\tsec, nsec, mono := runtimeNow()\n' +
    '\tif shift := StormShift.Load(); shift != 0 {\n' +
    '\t\tat := int64(nsec) + shift\n\t\tsec, at = sec+at/1e9, at%1e9\n' +
    '\t\tif at < 0 {\n\t\t\tsec, at = sec-1, at+1e9\n\t\t}\n\t\tnsec, mono = int32(at), mono+shift\n\t}\n',
  '\nfunc Now() Time {', '\nfunc Now() Time { return stormNow() }\n\n' +
    '// StormShift moves this process\'s clock.\nvar StormShift atomic.Int64\n\nfunc stormNow() Time {');
patch(path.join(src, 'cmd/api/main.go'), '\trunner.Start()\n', '\tstormControl(runner)\n');
put(path.join(src, 'cmd/api/storm_control.go'), source('controlSource'));
put(path.join(src, 'internal/jobs/storm_run.go'), source('runSource'));
fs.writeFileSync(path.join(out, 'overlay.json'), JSON.stringify({ Replace: overlay }));
execFileSync(path.join(root, 'bin/go'),
  ['build', '-overlay', path.join(out, 'overlay.json'), '-o', path.join(out, 'api'), './cmd/api'],
  { cwd: src, stdio: 'inherit', env: { ...process.env, GOROOT: root, GOTOOLCHAIN: 'local' } });
