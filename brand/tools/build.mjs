// Writes ../mark, the master files, from the drawing. Run: node brand/tools/build.mjs
// (The icons of the app, the site and the stores are rendered from the same pieces by landing/scripts/brand-icons.mjs,
// the animations by motion.mjs.)
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as K from './kit.mjs';
const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'mark');
mkdirSync(out, { recursive: true });
const save = (name, text) => writeFileSync(join(out, name), text);
const { C } = K;

save('squirrel.svg', K.svg(K.BOX, K.mark()));
save('squirrel-small.svg', K.svg(K.BOX, K.small()));
save('squirrel-one-colour.svg', K.svg(K.BOX, K.oneColour()));
save('squirrel-one-colour-on-ink.svg', K.svg(K.BOX, K.oneColour(C.paper)));
save('squirrel-glyph.svg', K.svg(K.GLYPHBOX, K.glyph()));
save('squirrel-trick.svg', K.svg(K.BOX, K.trick()));
save('squirrel-small-trick.svg', K.svg(K.BOX, K.smallTrick()));
save('acorn.svg', K.svg(K.ACORNBOX, K.acorn()));
save('squirrel-paper.svg', K.svg(K.PAPERBOX, K.paper()));
save('squirrel-paper-trick.svg', K.svg(K.PAPERBOX, K.paper(true)));
save('pixels-16.svg', K.pixelFile(K.pixels16(), 16));
save('pixels-16-watched.svg', K.pixelFile(K.pixels16(true), 16));
save('pixels-24.svg', K.pixelFile(K.pixels24(), 24));
save('app-icon-paper.svg', K.svg(K.BOX, K.icon()));
save('app-icon-ink.svg', K.svg(K.BOX, K.icon({ ground: C.ground })));
save('app-icon-round-paper.svg', K.svg(K.BOX, K.icon({ seat: 'round' })));
save('app-icon-round-ink.svg', K.svg(K.BOX, K.icon({ ground: C.ground, seat: 'round' })));
save('wordmark.svg', K.svg(K.WORDBOX, K.wordmark()));
save('wordmark-on-ink.svg', K.svg(K.WORDBOX, K.wordmark(C.paper)));
save('lockup.svg', K.svg(K.LOCKUPBOX, K.lockup()));
save('lockup-on-ink.svg', K.svg(K.LOCKUPBOX, K.lockup(C.paper)));

// The acting squirrel on a page of its own: what a site's hero lifts.
const { defs, sheets, script } = K.stage();
save('stage.html', `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>mitlist: the squirrel that hides its acorn</title>
<style>
body{margin:0;display:grid;place-items:center;min-height:100vh;background:${C.sheet}}
.stage{position:relative;aspect-ratio:1;width:100%;touch-action:pan-y;cursor:pointer}
.stage:focus-visible{outline:2px solid #753015;outline-offset:-3px}
.ly{position:absolute;overflow:visible;will-change:transform;pointer-events:none}
#stage{max-width:min(92vw,92vh)}
</style>
<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>${defs}</defs></svg>
<div class="stage" id="stage" role="button" tabindex="0" aria-label="Catch the squirrel hiding its acorn">
      ${sheets}
</div>
<script>
${script}
</script>
</html>
`);
console.log('mark written');
