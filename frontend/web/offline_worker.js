// Opens the app without a connection.
//
// tool/finish_web_build.dart puts this at the end of service_worker.js, so one
// worker does this and the notifications. In service_worker_off.js, the way
// out (docs/release-runbook.md), stands offline_worker_off.js instead.
//
// What keeps anyone from being left with an old version:
// * The page always comes from the server. The saved one is shown only when
//   the server does not answer, answers late, or answers with a 5xx.
// * A build is saved whole or not at all. Every file is checked against the
//   list the build carries (js/files.<build>.json), and the saved page, which
//   is what makes a build the saved one, is replaced last, in one step. The
//   files are kept by address, and an address with a hash never means two
//   things, so two builds cannot mix.
// * Only a page that runs asks for a build to be saved
//   (lib/utils/app_worker_web.dart), so one that does not start is not
//   what a person without a connection gets.
// * This file knows nothing of any one build. The browser asks the server for
//   it on every visit, past every cache. A new one takes over when the page
//   that runs has gone quiet: at once, it would cut off what the one before is
//   just handing to a page that loads (Safari does). The way out does not wait.
//
// Only files of the build are ever kept: no answers of the API, no pictures.
(function () {
  'use strict';

  // Another name when the way things are kept changes: activating drops the
  // others.
  const STORE = 'mitlist-app-1';
  const PAGE = '/index.html';

  // How long the server has for the page before the saved one is shown.
  const PATIENCE = 3000;

  // Files of a build whose address stays the same: what they are for (the
  // shared database worker, the scanner's, the browser itself) goes by it.
  const NAMED =
    /^\/((drift|scan)_worker\.dart\.js|manifest\.json|favicon(-32)?\.png|icons\/(Icon-192|badge-96)\.png)$/;
  const HASHED = /^\/(js|a|ck)\//;

  // Where a page of the app can be, as nginx sees it: not the API, not a file.
  const isAppPage = path =>
    !/^\/(api|healthz|readyz|\.well-known)(\/|$)/.test(path) &&
    !/\.[^/]*$/.test(path);

  const buildOf = html => {
    const meta = /<meta name="mitlist-build" content="([0-9a-f]+)">/.exec(html);
    return meta && meta[1];
  };
  // The server may give the same build drawn by CanvasKit (MITLIST_WEB_ENGINE).
  const drawnByCanvasKit = html => html.includes('<meta name="mitlist-engine"');
  const listOf = build => `/js/files.${build}.json`;
  const keyOf = (path, build) => HASHED.test(path) ? path : `${path}?${build}`;

  const drop = () => caches.delete(STORE);
  // Storage that is turned off, or broken, is as if nothing were kept.
  const find = key => caches
    .match(key, { cacheName: STORE, ignoreVary: true })
    .catch(() => undefined);
  // Nor does storage that hangs hold anyone up.
  const within = (time, promise) => {
    let timer;
    return Promise.race([promise, new Promise(done => {
      timer = setTimeout(done, time);
    })]).finally(() => clearTimeout(timer));
  };

  // The build of the page this worker gave last. The files with a fixed
  // address that follow go by it.
  let given = null;
  // The newest version did not come through and the page asks for the saved
  // one instead, for the next page only (invite_page.js).
  let wantsSaved = false;

  self.addEventListener('activate', event => {
    event.waitUntil(caches.keys().then(names => Promise.all(names
      .filter(name => name.startsWith('mitlist-app-') && name !== STORE)
      .map(name => caches.delete(name)))));
  });

  self.addEventListener('fetch', event => {
    const request = event.request;
    const url = new URL(request.url);
    if (request.method !== 'GET' || url.origin !== self.location.origin) return;
    if (request.mode === 'navigate') {
      if (isAppPage(url.pathname)) event.respondWith(givePage(event));
    } else if (HASHED.test(url.pathname)) {
      event.respondWith(giveHashed(request, url.pathname));
    } else if (NAMED.test(url.pathname)) {
      event.respondWith(giveNamed(request, url.pathname));
    }
  });

  async function givePage(event) {
    const asked = fetch(event.request);
    const kept = await within(PATIENCE, find(PAGE));
    if (!kept) {
      given = null;
      return asked;
    }
    const saved = buildOf(await kept.clone().text());
    const whole = asked.then(read);
    const patience = wantsSaved ? 0 : PATIENCE;
    wantsSaved = false;
    const page = await within(patience, whole.catch(() => undefined));
    if (page) {
      given = page.build;
      if (page.gone) event.waitUntil(drop());
      return page.answer;
    }
    given = saved;
    // It may still come. Then the next visit has the newest version, however
    // slow the connection.
    event.waitUntil(whole.then(late => {
      if (late.gone) return drop();
      if (late.build && late.build !== saved) return save({});
    }).catch(() => {}));
    return kept;
  }

  // Throws when the server is not there. A page that breaks off half way is no
  // page either.
  async function read(answer) {
    if (answer.status >= 500) throw answer;
    // A redirect (a proxy that wants a sign-in first), a refusal: for the
    // browser to deal with, and no reason to throw anything away.
    if (answer.status !== 200) return { answer };
    const build = buildOf(await answer.clone().text());
    // A page of a build that saves nothing, or not mitlist at all: an older
    // server is back, or another one lives here now. What the newest page of
    // this address does not want is not kept either.
    return { answer, build, gone: !build };
  }

  async function giveHashed(request, path) {
    const looked = find(path);
    const kept = await within(PATIENCE, looked);
    if (kept) return kept;
    try {
      return await fetch(request);
    } catch (error) {
      const late = await looked;
      if (late) return late;
      throw error;
    }
  }

  // The saved copy to a page of the saved build, and to no other.
  async function giveNamed(request, path) {
    if (given) {
      return await within(PATIENCE, find(keyOf(path, given))) || fetch(request);
    }
    try {
      return await fetch(request);
    } catch (error) {
      // Woken for this alone, long after the page.
      const page = await find(PAGE);
      const kept = page && await find(keyOf(path, buildOf(await page.text())));
      if (kept) return kept;
      throw error;
    }
  }

  // From the page that runs: {build, variant, switched, saveData}, or whether
  // there is a saved page to open.
  self.addEventListener('message', event => {
    const { mitlistSave: wish, mitlistOpenSaved: ask, mitlistTakeOver } =
      event.data || {};
    if (mitlistTakeOver) self.skipWaiting();
    if (wish) event.waitUntil(save(wish).catch(() => {}));
    if (ask) {
      event.waitUntil(find(PAGE).then(kept => {
        wantsSaved = !!kept;
        event.ports[0].postMessage(wantsSaved);
      }));
    }
  });

  // One at a time, whichever tab or worker asks.
  const save = wish => navigator.locks
    ? navigator.locks.request('mitlist-save', () => saveNow(wish))
    : (saving = saving.then(() => saveNow(wish), () => saveNow(wish)));
  let saving = Promise.resolve();

  async function saveNow({ build, variant, switched, saveData }) {
    const kept = await find(PAGE);
    const before = kept && await kept.text();
    const saved = kept && buildOf(before);
    if (!saved && saveData) return;
    if (saved && saved === build && drawnByCanvasKit(before) === !!switched) {
      try {
        return await complete(build, saved, variant);
      } catch (_) {
        // A file is gone here, and at the server too: take what it has now.
      }
    }
    const page = await fetch(PAGE, { cache: 'no-store' });
    if (!page.ok || page.redirected) return;
    const html = await page.clone().text();
    const newest = buildOf(html);
    if (!newest || !/<\/html>\s*$/.test(html)) return;
    await complete(newest, saved, variant, page);
  }

  // Fetches what is missing of [build] and, once all of it is here, makes it
  // the saved one with [page] and lets go of the one before.
  async function complete(build, saved, variant, page) {
    const list = await listFor(build);
    if (!list) return;
    const store = await caches.open(STORE);
    const before = (await store.keys()).map(addressOf);
    // Asked by this worker itself, not by a page: the cut it already has.
    const has = part => before.some(key => part.test(key));
    variant = variant || (saved && (has(/^\/ck\/[^/]+\/chromium\//) ? 'chromium'
      : has(/^\/ck\//) ? 'full' : 'light'));
    const wanted = new Map();
    for (const file of list.files) {
      // Most browsers draw with our own engine ('light'), a file of 24 KB.
      // CanvasKit comes in two cuts; the others use the one or the other.
      const cut = /^\/ck\/[^/]+\/(chromium\/)?/.exec(file[0]);
      if (cut && variant && (variant === 'light' || (variant === 'chromium') !== !!cut[1])) continue;
      wanted.set(keyOf(file[0], build), file);
    }
    const whole = new Set([PAGE, listOf(build), ...wanted.keys()]);
    const keep = new Set(whole);
    if (page && saved && saved !== build) {
      const old = await listFor(saved).catch(() => null);
      for (const [path] of old ? old.files : []) keep.add(keyOf(path, saved));
      keep.add(listOf(saved));
    }
    // What an attempt that broke off left of a build that never became whole.
    // An attempt at this one goes on where it stopped.
    if (page) await letGo(store, key => !keep.has(key));

    const missing = [...wanted].filter(([key]) => !before.includes(key));
    if (!await roomFor(missing.reduce((sum, [, file]) => sum + file[1], 0))) return;
    try {
      // A few at a time, for a line that takes long to answer.
      const next = missing.values();
      let failed;
      await Promise.all(Array.from({ length: 6 }, async () => {
        for (const [key, [path, , hash]] of next) {
          if (failed) return;
          try {
            await store.put(key, await fetchFile(path, hash));
          } catch (error) {
            failed = failed || error;
          }
        }
      }));
      if (failed) throw failed;
      await store.put(listOf(build), new Response(JSON.stringify(list)));
      if (page) await store.put(PAGE, page);
    } catch (error) {
      // No room after all: what is saved stays, the beginnings go.
      if (error && error.name === 'QuotaExceededError') {
        if (saved) await letGo(store, key => missing.some(file => file[0] === key));
        else await drop();
      }
      throw error;
    }
    if (page) await letGo(store, key => !whole.has(key));
  }

  async function listFor(build) {
    const answer = await find(listOf(build)) || await fetch(listOf(build));
    if (!answer.ok) return null;
    const list = await answer.json();
    return list.build === build ? list : null;
  }

  // From the browser's own cache where it has it, which it does for what the
  // page has used. The browser checks the hash, so half a file, or a page in
  // its place, is refused.
  async function fetchFile(path, hash) {
    const get = cache => fetch(path, { cache, integrity: hash, priority: 'low' })
      .then(answer => {
        if (!answer.ok) throw new Error(`${path}: ${answer.status}`);
        return answer;
      });
    if (!HASHED.test(path)) return get('no-cache');
    return get('default').catch(() => get('reload'));
  }

  async function letGo(store, which) {
    for (const request of await store.keys()) {
      if (which(addressOf(request))) await store.delete(request);
    }
  }

  const addressOf = request => {
    const url = new URL(request.url);
    return url.pathname + url.search;
  };

  // Not the last of a small phone's storage: what people write goes there too.
  async function roomFor(bytes) {
    if (!bytes || !navigator.storage || !navigator.storage.estimate) return true;
    const { quota, usage } = await navigator.storage.estimate();
    return !quota || quota - usage > 3 * bytes + 50e6;
  }
})();
