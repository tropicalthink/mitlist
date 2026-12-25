// Writes the squirrel of the terminal into the scripts people who host mitlist themselves run (selfhost/install.sh
// and selfhost/mitlist), between the two marks each of them has. It is the 16 pixels placed by hand (kit.terminal),
// so it is never typed: run this after the drawing changes.
//
//   node brand/tools/terminal.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as K from './kit.mjs';
const selfhost = join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'selfhost');
const open = '# >>> squirrel', close = '# <<< squirrel';

// One printf per kind of terminal: the art is its format, with every escape written the way POSIX sh reads it.
const art = colours => "printf '\\n" + K.terminal(false, colours).map(line => '  ' + line.replaceAll('\x1b', '\\033') + '\\n').join('') + "'";
const block = [
  open + ': made by brand/tools/terminal.mjs from the drawing; change it there, not here.',
  '# Only for a terminal that shows colour, never in output a program reads. Says whether it drew.',
  'squirrel() {',
  '  [ -t 1 ] || return 1',
  '  [ -z "${NO_COLOR:-}" ] || return 1',
  '  case "${COLORTERM:-}/${TERM:-dumb}" in',
  '    */dumb) return 1 ;;',
  '    truecolor/* | 24bit/*) ' + art('true') + ' ;;',
  '    *256color*) ' + art('256') + ' ;;',
  '    *) return 1 ;;',
  '  esac',
  '}',
  close,
].join('\n');

for (const name of ['install.sh', 'mitlist']) {
  const file = join(selfhost, name), text = readFileSync(file, 'utf8');
  const from = text.indexOf(open), to = text.indexOf(close);
  if (from < 0 || to < from) throw new Error(name + ' has lost its squirrel marks (' + open + ' ... ' + close + ')');
  writeFileSync(file, text.slice(0, from) + block + text.slice(to + close.length));
  console.log('wrote selfhost/' + name);
}
