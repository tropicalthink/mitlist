#!/usr/bin/env python3
"""Reads photos with the scanner's own web worker in a real browser.

    python tool/fetch_ocr_models.py --web     # with the one scanner on
    dart compile js -O4 web/scan_worker.dart -o web/scan_worker.dart.js
    python tool/scan_bar/web.py JOBS OUT.json [chromium|firefox] [--models DIR]

JOBS is a file with one receipt photo per line, or what items.dart --ask wrote
(photos of lists, each with a household). OUT.json is for score.dart or for
items.dart --read. The photos stay on this machine: the browser gets them from
a server on 127.0.0.1.
"""

import argparse
import http.server
import json
import shutil
import subprocess
import tempfile
import threading
from pathlib import Path

FRONTEND = Path(__file__).resolve().parents[2]
PAGE = """<!doctype html><body><script>
(async () => {
  const jobs = await (await fetch('/jobs')).json();
  const send = (o) => fetch('/result', {method: 'POST', body: JSON.stringify(o)});
  let gap = 0, last = performance.now();
  (function tick() { const n = performance.now(); gap = Math.max(gap, n - last); last = n; requestAnimationFrame(tick); })();
  const worker = new Worker('/scan_worker.dart.js');
  worker.onerror = (e) => send({error: 'worker: ' + e.message});
  const out = [];
  for (const [i, job] of jobs.entries()) {
    const photo = new Uint8Array(await (await fetch('/photo/' + i)).arrayBuffer());
    const start = performance.now();
    const reply = await new Promise((done) => {
      worker.onmessage = (e) => { if (e.data.lines || e.data.error) done(e.data); };
      worker.postMessage({id: i, models: location.origin + '/models/', runtime: location.origin + '/scan/',
        photo, kind: job.kind, household: JSON.stringify(job.household)});
    });
    out.push({ms: Math.round(performance.now() - start), error: reply.error, lines: JSON.parse(reply.lines || '[]')});
  }
  send({agent: navigator.userAgent, longest_frame_ms: Math.round(gap), out});
})();
</script>"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("jobs", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("browser", nargs="?", default="chromium", choices=("chromium", "firefox"))
    parser.add_argument("--models", type=Path, default=FRONTEND / "assets/models/scan")
    parser.add_argument("--timeout", type=float, default=3000)
    args = parser.parse_args()
    text = args.jobs.read_text(encoding="utf-8")
    lists = text.lstrip().startswith("[")
    jobs = json.loads(text) if lists else [
        {"photo": p, "kind": "document", "household": {}} for p in text.split("\n") if p]
    done, answer = threading.Event(), {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def reply(self, body: bytes, kind: str) -> None:
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            name = self.path.rsplit("/", 1)[-1]
            if self.path == "/":
                self.reply(PAGE.encode(), "text/html")
            elif self.path == "/jobs":
                self.reply(json.dumps(jobs).encode(), "application/json")
            elif self.path.startswith("/photo/"):
                self.reply(Path(jobs[int(name)]["photo"]).read_bytes(), "application/octet-stream")
            else:
                folder = {"/models": args.models, "/scan": FRONTEND / "web/scan"}.get(
                    self.path.rsplit("/", 1)[0], FRONTEND / "web")
                file = folder / name
                if not file.is_file():
                    self.send_error(404)
                    return
                kinds = {".js": "text/javascript", ".mjs": "text/javascript", ".wasm": "application/wasm"}
                self.reply(file.read_bytes(), kinds.get(file.suffix, "application/octet-stream"))

        def do_POST(self):
            answer.update(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
            self.reply(b"", "text/plain")
            done.set()

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_port}/"
    profile = tempfile.mkdtemp()
    command = {
        "chromium": ["chromium", "--headless=new", "--disable-gpu", "--no-first-run", f"--user-data-dir={profile}", url],
        "firefox": ["firefox", "--headless", "--no-remote", "--profile", profile, url],
    }[args.browser]
    browser = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        finished = done.wait(args.timeout)
    finally:
        browser.terminate()
        try:
            browser.wait(10)
        except subprocess.TimeoutExpired:
            browser.kill()
        shutil.rmtree(profile, ignore_errors=True)
    if not finished or "error" in answer:
        print(answer.get("error", "the browser did not finish"))
        return 1
    out = answer["out"]
    if lists:
        result = {"lines": [o["lines"] for o in out], "ms": [o["ms"] for o in out]}
    else:
        result = {"engine": args.browser, "kind": "document", "pages": {
            Path(job["photo"]).stem: {"ms": o["ms"], "lines": [
                {"text": line[0], "confidence": line[1], "box": [round(v) for v in line[3]], "others": line[4]}
                for line in o["lines"]]}
            for job, o in zip(jobs, out)}}
    args.out.write_text(json.dumps(result, ensure_ascii=False), encoding="utf-8")
    times = sorted(o["ms"] for o in out)
    print(f"{len(out)} read, {sum(bool(o.get('error')) for o in out)} failed, median {times[len(times) // 2]} ms, "
          f"longest frame on the page {answer['longest_frame_ms']} ms")
    for o in out:
        if o.get("error"):
            print(o["error"])
            break
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
