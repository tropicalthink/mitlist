// node tool/words_bench.js compiled.js
const fs = require('fs');
globalThis.self = globalThis;
globalThis.dartPrint = (s) => console.log(s);
globalThis.wordNames = fs.readFileSync('assets/words/names.tsv', 'utf8');
const m = fs.readFileSync('assets/words/model.bin');
globalThis.wordModel = m.buffer.slice(m.byteOffset, m.byteOffset + m.length);
(0, eval)(fs.readFileSync(process.argv[2], 'utf8'));
