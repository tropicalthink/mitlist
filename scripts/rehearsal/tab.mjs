// A browser tab that stays open while the server under it changes: the live web
// app, then the new one, back to the live one, both at once, and a gap with no
// server. run.sh starts it; it needs playwright-core and a chromium.
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';

const {chromium} = createRequire(process.env.PLAYWRIGHT + '/')('playwright-core');
const HOST = process.env.REHEARSAL_HOST ?? 'ada';
const SHOTS = process.env.SHOTS;
const ssh = (...words) => execFileSync('ssh', [HOST, ...words]).toString().trim();
const route = (...who) => ssh('bash', 'mitlist-build/reh/server/route.sh', ...who);
const sql = (query) => ssh(`docker exec mitlist-build-reh-pg1 psql -U postgres -d live -Atc "${query}"`);
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
let failed = 0;
const check = (what, ok, detail = '') => {
  console.log(ok ? 'ok' : 'FAIL', what, ok ? '' : detail);
  if (!ok) failed++;
};

const browser = await chromium.launch({
  executablePath: process.env.CHROMIUM ?? '/usr/bin/chromium',
  args: [
    '--no-first-run', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
    '--host-resolver-rules=MAP *.mitlist.test 127.0.0.1:18990',
    '--unsafely-treat-insecure-origin-as-secure=http://app.mitlist.test,http://api.mitlist.test',
  ],
});
const context = await browser.newContext({viewport: {width: 390, height: 844}, locale: 'en-US'});
// Turns the app's screen reader tree on: it is what these checks read.
await context.addInitScript(() => {
  sessionStorage.setItem('mitlist_screen_reader', '1');
  const all = (root, out = []) => {
    for (const e of root.querySelectorAll('*')) {
      out.push(e);
      if (e.shadowRoot) all(e.shadowRoot, out);
    }
    return out;
  };
  window.__read = () => all(document).flatMap((e) => {
    const tag = e.tagName.toLowerCase();
    const field = tag === 'input' || tag === 'textarea';
    const text = (e.getAttribute('aria-label') ||
      [...e.childNodes].filter((n) => n.nodeType === 3 || n.tagName === 'SPAN').map((n) => n.textContent).join('')).trim();
    if (!field && e.getAttribute('role') !== 'button' && !(text && tag.startsWith('flt-semantics'))) return [];
    const r = e.getBoundingClientRect();
    return r.width < 2 || r.height < 2 ? [] : [{text, x: r.x + r.width / 2, y: r.y + r.height / 2}];
  });
  const timer = setInterval(() => {
    const e = all(document).find((e) => e.tagName === 'FLT-SEMANTICS-PLACEHOLDER');
    if (e) {
      const r = e.getBoundingClientRect();
      e.dispatchEvent(new MouseEvent('click', {bubbles: true, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2}));
    } else if (all(document).some((e) => e.tagName === 'FLT-SEMANTICS')) clearInterval(timer);
  }, 150);
});
const page = await context.newPage();
let broken = [];
page.on('response', (r) => {
  const html = /html/.test(r.headers()['content-type'] ?? '');
  if (r.status() >= 400 || (html && /\.(js|json|wasm|ttf|otf|bin)(\?|$)/.test(r.url()))) broken.push(r.status() + ' ' + r.url());
});
page.on('pageerror', (e) => broken.push(`${e.name} ${e.message} ${e.stack ?? ''}`.slice(0, 900)));

const read = () => page.evaluate(() => window.__read()).catch(() => []);
const see = async (what, ms = 40000) => {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(250)) {
    const found = (await read()).find((e) => what.test(e.text));
    if (found) return found;
  }
  return null;
};
const tap = async (what, ms = 20000) => {
  const found = await see(what, ms);
  if (!found) return false;
  await page.mouse.click(found.x, found.y);
  await sleep(700);
  return true;
};
const typed = () => page.evaluate(() => {
  let e = document.activeElement;
  while (e?.shadowRoot?.activeElement) e = e.shadowRoot.activeElement;
  return e?.value ?? null;
});
const add = async (words) => {
  // Types only once the field has the focus, and presses Enter only once it
  // holds the words, so a slow machine is not mistaken for a lost line.
  for (let i = 0; i < 20 && (await typed()) !== ''; i++) {
    await tap(/What do you need|Add an? item|Add item/);
    await sleep(500);
  }
  await page.keyboard.type(words, {delay: 40});
  for (let i = 0; i < 40 && (await typed()) !== words; i++) await sleep(250);
  if ((await typed()) !== words) return check(`the add line takes "${words}"`, false, 'it holds ' + (await typed()));
  await page.keyboard.press('Enter');
  check(`"${words}" is on the list`, !!(await see(new RegExp('^' + words), 15000)));
};
const arrives = async (words, ms = 30000) => {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(1000)) {
    if (sql(`select count(*) from list_items where name = '${words}'`) === '1') return true;
  }
  return false;
};
const step = async (name, words, open = true) => {
  if (open) await tap(/^Groceries/);
  await add(words);
  await tap(/^Back$/);
  check(`${name}: what was added arrives once`, await arrives(words), (await read()).map((e) => e.text).slice(0, 15).join(' / '));
  if (SHOTS) await page.screenshot({path: `${SHOTS}/${name.replaceAll(' ', '-')}.png`});
};
const nothingBroken = (name) => {
  check(`${name}: no file or request failed`, broken.length === 0, [...new Set(broken)].slice(0, 8).join('\n     '));
  broken = [];
};

const people = () => Number(sql('select count(*) from users')) * 1000 + Number(sql('select count(*) from groups'));
const before = people();
route('old');
await page.goto('http://app.mitlist.test/');
await see(/What do you need/);
// A live app from before 1.2 makes its list on the visit and moves to it by
// itself; with a screen reader on, the add line it brings along is deaf until
// the list is opened again. A later one makes nothing for a visit alone: the
// first line typed there starts it.
let moved = false;
for (let i = 0; i < 20 && !(moved = page.url().includes('/lists/')); i++) await sleep(500);
if (moved) {
  await sleep(3000);
  await tap(/^Back$/);
}
await step('the live app', 'tea', moved);
broken = [];

route('new');
for (const tab of [/^Chores/, /^Money/, /^Kitchen/, /^Home/, /^Lists/]) {
  check(`an open tab after the change: ${tab.source.slice(1)} opens`, await tap(tab, 8000));
  await sleep(1500);
}
await step('an open tab after the change', 'salt');
// The live app logs an error of its own when its stream is cut; it goes on.
broken = broken.filter((what) => /^\d/.test(what));
nothingBroken('an open tab after the change');

await page.reload();
await step('the new app', 'rice');
nothingBroken('the new app');

route('old');
await page.reload();
await step('the way back', 'oil');
broken = [];

route('both');
const slow = [];
for (let i = 0; i < 6; i++) {
  await page.goto('http://app.mitlist.test/lists').catch(() => {});
  if (!(await see(/Groceries/, 30000))) slow.push(i);
}
check('old and new at once: six loads all come up', slow.length === 0, 'stuck: ' + slow);

route('new');
await page.goto('http://app.mitlist.test/lists');
await see(/Groceries/);
await sleep(2000);
route('new', 'none');
await tap(/^Groceries/);
await add('pepper');
await tap(/^Back$/);
await sleep(8000);
check('no server for a while: the lists stay on screen', !!(await see(/Groceries/, 2000)));
route('new');
check('no server for a while: what was added arrives after', await arrives('pepper', 60000));
check('the person stayed one account in one household', people() - before === 1001);
await browser.close();
process.exit(failed ? 1 : 0);
