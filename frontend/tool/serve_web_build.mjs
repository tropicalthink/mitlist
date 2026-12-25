// Serves a finished web build the way the web image's nginx does
// (nginx/default.conf.template), for measuring on a laptop without Docker:
//
//   node tool/serve_web_build.mjs --dir build/web --api http://127.0.0.1:8000 [--port 8141]
//
// The .br and .gz copies (nginx/precompress.sh) go to browsers that take
// them, the hashed files (/js/, /a/, /ck/) may be kept for good, everything
// else is asked for again, an unknown path is the app's page, and /api,
// /healthz and /readyz go to the server at --api, live stream included.
// For tool/web_load_bench.mjs, tool/first_visit_journey.mjs and tool/web_feel.mjs.
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';

const args = {};
for (let i = 2; i < process.argv.length; i += 2) {
  args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
}
const root = path.resolve(args.dir ?? 'build/web');
const api = new URL(args.api ?? 'http://127.0.0.1:8000');
const port = Number(args.port ?? 8141);

const types = {
  html: 'text/html; charset=utf-8', js: 'application/javascript', mjs: 'application/javascript',
  json: 'application/json', wasm: 'application/wasm', ttf: 'font/ttf', otf: 'font/otf',
  png: 'image/png', svg: 'image/svg+xml', css: 'text/css', txt: 'text/plain', bin: 'application/octet-stream',
  ico: 'image/x-icon', webp: 'image/webp', jpg: 'image/jpeg', tsv: 'text/tab-separated-values',
};
const hashed = /^\/(js|a|ck)\//;
const neverThePage = /^\/(js|a|ck|assets|canvaskit|scan)\/|^\/scan_worker\.dart\.js$/;

function fileAt(urlPath) {
  const file = path.join(root, path.normalize(decodeURIComponent(urlPath)));
  if (!file.startsWith(root)) return null;
  try {
    const stat = fs.statSync(file);
    if (stat.isFile()) return { file, stat };
    if (stat.isDirectory()) return fileAt(path.posix.join(urlPath, 'index.html'));
  } catch {}
  return null;
}

function proxy(req, res) {
  const out = http.request({
    host: api.hostname, port: api.port, path: req.url, method: req.method,
    headers: { ...req.headers, 'x-forwarded-proto': 'http', 'x-forwarded-for': req.socket.remoteAddress ?? '' },
  }, (answer) => {
    res.writeHead(answer.statusCode ?? 502, answer.headers);
    answer.pipe(res);
  });
  out.on('error', () => { if (!res.headersSent) res.writeHead(502); res.end(); });
  res.on('close', () => out.destroy());
  req.pipe(out);
}

http.createServer((req, res) => {
  let urlPath = new URL(req.url, 'http://x').pathname;
  if (urlPath.startsWith('/api/') || urlPath === '/healthz' || urlPath === '/readyz') return proxy(req, res);
  let found = fileAt(urlPath);
  let status = 200;
  if (!found) {
    if (neverThePage.test(urlPath)) status = 404;
    else { urlPath = '/index.html'; found = fileAt(urlPath); }
  }
  if (!found) {
    res.writeHead(404, { 'cache-control': 'no-store' });
    return res.end();
  }
  const cache = urlPath === '/index.html' ? 'no-cache, no-store, must-revalidate'
    : hashed.test(urlPath) ? 'public, max-age=31536000, immutable' : 'no-cache';
  const etag = `"${found.stat.mtimeMs.toString(16)}-${found.stat.size.toString(16)}"`;
  const headers = {
    'content-type': types[path.extname(found.file).slice(1)] ?? 'application/octet-stream',
    'cache-control': cache, etag, vary: 'Accept-Encoding',
  };
  if (req.headers['if-none-match'] === etag) {
    res.writeHead(304, headers);
    return res.end();
  }
  const takes = String(req.headers['accept-encoding'] ?? '');
  let send = found.file;
  for (const [ext, name] of [['.br', 'br'], ['.gz', 'gzip']]) {
    if (new RegExp(`(^|[ ,])${name}\\b`).test(takes) && fs.existsSync(found.file + ext)) {
      send = found.file + ext;
      headers['content-encoding'] = name;
      break;
    }
  }
  headers['content-length'] = fs.statSync(send).size;
  res.writeHead(status, headers);
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(send).pipe(res);
}).listen(port, '127.0.0.1', () => console.log(`serving ${root} on http://127.0.0.1:${port}, /api -> ${api.origin}`));
