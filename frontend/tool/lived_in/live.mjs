// Lives fourteen months in a few made-up households (households.mjs) against a
// real local server, day by day, so that every screen can be looked at with
// what a household has after a year: lists, bills, meals, notes, news, people
// who came and went. Every row is made through the API, at its own time: the
// server's clock is moved (clock_api.mjs), its jobs run each morning.
//
//   docker run -d --name lived-in-pg --tmpfs /var/lib/postgresql/data \
//     -e POSTGRES_USER=pg -e POSTGRES_PASSWORD=pg -p 127.0.0.1:55690:5432 postgres:16-alpine
//   node tool/lived_in/clock_api.mjs /tmp/lived/api
//   node tool/lived_in/live.mjs --api /tmp/lived/api/api --out /tmp/lived \
//     --psql "docker exec -i lived-in-pg psql -U pg" --db postgres://pg:pg@127.0.0.1:55690
//   node tool/lived_in/screens.mjs --out /tmp/lived --web build/web ...   (the pictures)
//
// It takes some minutes, drops and makes the database "lived_in" there, and
// ends today, so live it again when the days have moved on. --out gets
// world.json (who is who, their passwords) and the server's log. --days 60 is a
// short life, --only flat,couple some of the households. --photos is an address
// that serves 00.jpg, 01.jpg and so on for the recipes.
import { execFileSync, spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { households } from './households.mjs';
import { startApi, sleep } from './server.mjs';

const args = {};
for (let i = 2; i < process.argv.length; i += 2) args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
const out = path.resolve(args.out);
const days = Number(args.days ?? 425);
const photos = args.photos ?? 'http://127.0.0.1:8391';
const only = args.only?.split(',');
const homes = households.filter((h) => !only || only.includes(h.key));
fs.mkdirSync(out, { recursive: true });

// The same life every time.
let seed = 7;
const rnd = () => {
  seed = (seed + 0x6D2B79F5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const chance = (p) => rnd() < p;
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
const pick = (list) => list[Math.floor(rnd() * list.length)];
const some = (list, n) => [...list].map((x) => [rnd(), x]).sort((a, b) => a[0] - b[0]).slice(0, n).map((x) => x[1]);

// ---------------------------------------------------------------------------
// The server and its clock
// ---------------------------------------------------------------------------

const [psqlCmd, ...psqlArgs] = args.psql.split(' ');
const sqlOnce = (db, q) => execFileSync(psqlCmd, [...psqlArgs, '-d', db, '-v', 'ON_ERROR_STOP=1', '-qAt'], { input: q, encoding: 'utf8' }).trim();
sqlOnce('postgres', 'DROP DATABASE IF EXISTS lived_in WITH (FORCE);');
sqlOnce('postgres', 'CREATE DATABASE lived_in;');
sqlOnce('postgres', 'ALTER DATABASE lived_in SET search_path = public, pg_catalog;');
sqlOnce('lived_in', "CREATE TABLE storm_clock (shift interval NOT NULL); INSERT INTO storm_clock VALUES ('0');" +
  "CREATE FUNCTION public.now() RETURNS timestamptz LANGUAGE sql STABLE PARALLEL SAFE AS 'SELECT pg_catalog.now() + (SELECT shift FROM public.storm_clock)';" +
  "CREATE FUNCTION public.clock_timestamp() RETURNS timestamptz LANGUAGE sql VOLATILE AS 'SELECT pg_catalog.clock_timestamp() + (SELECT shift FROM public.storm_clock)';");
const psql = spawn(psqlCmd, [...psqlArgs, '-d', 'lived_in', '-qAt'], { stdio: ['pipe', 'pipe', 'inherit'] });
let waiting = [];
psql.stdout.on('data', (d) => { for (const _ of String(d).matchAll(/done/g)) waiting.shift()?.(); });
const sql = (q) => new Promise((r) => { waiting.push(r); psql.stdin.write(q + '\n\\echo done\n'); });

const port = Number(args.port ?? 8390);
const control = 'http://127.0.0.1:' + (port + 1);
const server = await startApi({ api: args.api, port, control: port + 1, db: args.db + '/lived_in', out, clock: true });
const base = server.base;
process.on('uncaughtException', (e) => { console.error(e); server.stop(); process.exit(1); });

let shift = 0;
const today = new Date();
const wall = (d, hhmm) => {
  const t = new Date(today);
  t.setDate(t.getDate() + d);
  const [h, m] = hhmm.split(':').map(Number);
  t.setHours(h, m, int(0, 59), 0);
  return t;
};
async function setClock(t) {
  shift = Math.min(0, t.getTime() - Date.now());
  await Promise.all([
    sql("UPDATE storm_clock SET shift = '" + shift / 1000 + " seconds';"),
    fetch(control + '/clock?shift=' + Math.round(shift * 1e6)),
  ]);
}
const now = () => new Date(Date.now() + shift);
const at = async (d, hhmm) => setClock(wall(d, hhmm));
const job = (name) => fetch(control + '/job?name=' + name);
const dayOf = (d) => {
  const t = wall(d, '12:00');
  return t.getFullYear() + '-' + String(t.getMonth() + 1).padStart(2, '0') + '-' + String(t.getDate()).padStart(2, '0');
};

const refusals = {};
async function call(p, method, route, body, raw) {
  for (let i = 0; ; i++) {
    const r = await fetch(raw ?? base + '/api/v1' + route, {
      method,
      headers: {
        ...(raw ? {} : { 'Content-Type': 'application/json' }),
        'X-Forwarded-For': '10.' + int(0, 255) + '.' + int(0, 255) + '.' + int(1, 254),
        ...(p?.token ? { Authorization: 'Bearer ' + p.token } : {}),
        ...(method !== 'GET' && !raw ? { 'Idempotency-Key': randomUUID() } : {}),
      },
      body: body === undefined ? undefined : raw ? body : JSON.stringify(body),
    });
    const text = await r.text();
    if (r.status === 401 && p?.email && i === 0) { await login(p); continue; }
    if (r.status === 429 && i < 5) { await sleep(300); continue; }
    let json = null;
    try { json = JSON.parse(text); } catch {}
    if (!r.ok) {
      const key = method + ' ' + route.replace(/[0-9a-f-]{36}/g, ':id').split('?')[0] + ' ' + r.status + ' ' + text.slice(0, 160);
      refusals[key] = (refusals[key] ?? 0) + 1;
    }
    return { ok: r.ok, status: r.status, body: json, text };
  }
}
async function must(...a) {
  const r = await call(...a);
  if (!r.ok) throw new Error(a[1] + ' ' + a[2] + ' ' + r.status + ' ' + r.text);
  return r.body;
}
async function login(p) {
  const j = await must(null, 'POST', '/auth/login', { email: p.email, password: p.password });
  p.token = j.access_token;
}
async function person(name, language) {
  const email = name.toLowerCase().normalize('NFD').replace(/[^a-z]+/g, '') + '.' + randomUUID().slice(0, 6) + '@example.org';
  const p = { name, language, email, password: 'Correct-Horse-9!' };
  await must(null, 'POST', '/auth/register', { email, password: p.password, first_name: name, last_name: '' });
  await login(p);
  p.id = (await must(p, 'GET', '/auth/me')).id;
  await call(p, 'PATCH', '/auth/me', { language });
  return p;
}
async function moveIn(h, p) {
  if (!h.members.length) {
    h.id = (await must(p, 'POST', '/groups', { name: h.name, currency: h.currency, time_zone: h.zone })).id;
  } else {
    const code = (await must(h.members[0], 'POST', '/groups/' + h.id + '/members', { role: 'member' })).code;
    if (p.guest) {
      const g = await must(null, 'POST', '/auth/guest?invite_code=' + code, { language: p.language });
      p.token = g.access_token;
      p.id = g.user?.id ?? (await must(p, 'GET', '/auth/me')).id;
    }
    await must(p, 'POST', '/groups/join', { code });
  }
  h.members.push(p);
}

// ---------------------------------------------------------------------------
// What a day holds
// ---------------------------------------------------------------------------

const poured = /milch|melk|milk|saft|wasser|öl$| oil|olie/i;
const weighed = /mehl|reis|kartoffel|karotten|hack|brust|lachs|zwiebeln|tomaten$|flour|rice|potato|carrots|salmon|thighs|bloem|rijst|aardappel|wortels|uien|kipfilet/i;
const notFood = /papier|rolle|folie|beutel|mittel|tabs|batterien|katzen|zahn|gel$|schwämme|streu|roll$|liquid|tablets|bags$|paste$|nappies|cat food|tabletten|zakken|tandpasta|🍷|🍺|🍪|bier|chips|crisps|gummi|die große/i;
const line = (name) => {
  const [quantity, unit] = chance(0.5) ? [1, null] : poured.test(name) ? [pick([1, 2]), 'l'] : weighed.test(name) ? pick([[500, 'g'], [1, 'kg'], [2, 'kg']]) : [pick([2, 3, 6]), null];
  return { name, quantity, ...(unit ? { unit } : {}), ...(chance(0.05) ? { note: pick(['bio', 'nur wenn im Angebot', '!!']) } : {}) };
};
async function ops(p, list) {
  for (let i = 0; i < list.length; i += 90) await must(p, 'POST', '/lists/ops', { ops: list.slice(i, i + 90) });
}
async function add(p, list, names) {
  const rows = [];
  for (const name of names) {
    const r = await call(p, 'POST', '/lists/' + list.id + '/items', list.type === 'todo' ? { name, quantity: 1 } : line(name));
    if (r.ok) rows.push(r.body.id);
  }
  list.open.push(...rows);
}
const tick = (p, list, ids) => ops(p, ids.map((id) => ({ method: 'PATCH', path: '/lists/' + list.id + '/items/' + id, body: { checked: true } })))
  .then(() => { list.open = list.open.filter((x) => !ids.includes(x)); });

async function expense(h, d, description, amount, more = {}) {
  const payer = more.payer ?? pick(h.members);
  const who = more.who ?? (chance(0.85) || h.members.length < 3 ? h.members : some(h.members, int(2, h.members.length - 1)));
  return call(payer, 'POST', '/expenses', {
    group_id: h.id, payer_id: payer.id, amount, description, currency: more.currency ?? h.currency,
    ...(more.rate ? { fx_rate: more.rate } : {}),
    date: now().toISOString(), ...(more.category ? { category: more.category } : {}), notes: more.notes ?? '',
    split_mode: 'equal', splits: who.map((p) => ({ user_id: p.id })),
  });
}
const price = () => pick([int(79, 990), int(990, 4200), int(1500, 9900), int(1500, 6500)]);

async function morning(h, d) {
  for (const [i, [name, language, joins, leaves]] of h.people.entries()) {
    if (joins === d) {
      const p = await person(name, language);
      await moveIn(h, p);
      if (i === 0) await firstDay(h);
      for (const [name, who] of h.sections ?? []) {
        const s = h.sectionIds?.[name];
        if (s && who.includes(i)) await call(p, 'POST', '/groups/' + h.id + '/sections/' + s + '/members/me');
      }
    }
    if (leaves === d) {
      const p = h.members.find((m) => m.name === name);
      await call(p, 'DELETE', '/groups/' + h.id + '/members/' + p.id);
      h.members = h.members.filter((m) => m !== p);
    }
  }
  if (h.guest === d) await moveIn(h, { guest: true, language: 'en', name: 'guest' });
  for (const [name, type, made, how] of h.lists) {
    if (made !== d) continue;
    const list = { name, type, how, made, open: [], id: (await must(pick(h.members), 'POST', '/lists', { group_id: h.id, name, type })).id };
    h.open.push(list);
    if (how.section !== undefined) await call(h.members[0], 'PUT', '/lists/' + list.id + '/section', { section_id: h.sectionIds[h.sections[how.section][0]] });
    const names = how.words ?? (how.few ? some(h.words.groceries, how.few) : how.long
      ? Array.from({ length: how.long }, (_, i) => h.words.groceries[i % h.words.groceries.length] + ['', ' für Samstag', ' (Reserve)'][Math.floor(i / h.words.groceries.length)]) : []);
    for (const [part, p] of some(h.members, 3).entries()) await add(p, list, names.filter((_, i) => i % Math.min(3, h.members.length) === part));
    if (how.long) await tick(pick(h.members), list, list.open.slice(0, 48));
  }
  for (const list of h.open) {
    if (list.how.open !== undefined && d === list.made + 6) await tick(pick(h.members), list, list.open.slice(0, list.open.length - list.how.open));
    if (list.how.archive === d) await call(h.members[0], 'POST', '/lists/' + list.id + '/archive');
  }
}

async function firstDay(h) {
  const p = h.members[0];
  h.sectionIds = {};
  for (const [name] of h.sections ?? []) h.sectionIds[name] = (await must(p, 'POST', '/groups/' + h.id + '/sections', { name })).id;
  for (const [description, amount, day] of h.bills) {
    const due = new Date(now());
    due.setDate(day);
    due.setHours(9, 30, 0, 0);
    if (due <= now()) due.setMonth(due.getMonth() + 1);
    h.waiting.push([1, () => call(p, 'POST', '/recurring-expenses', {
      group_id: h.id, payer_id: pick(h.members).id, amount, description, currency: h.currency, frequency: 'monthly',
      next_due: due.toISOString(), is_active: true, split_mode: 'equal', split_inputs: h.members.map((m) => ({ user_id: m.id })),
    })]);
  }
  for (const [i, name] of h.words.chores.entries()) {
    h.waiting.push([2 + i * 3, async () => {
      const chore = await call(p, 'POST', '/chores', {
        group_id: h.id, name, rotation_type: 'rotate', frequency: i === 4 ? 'monthly' : 'weekly', period_interval: i % 3 === 2 ? 2 : 1,
        period_config: [['monday', 'thursday', 'saturday', 'sunday'][i % 4]], start_date: now().toISOString(),
        assignment_type: i % 3 ? 'who-least-did-first' : 'round-robin', assignment_config: h.members.map((m) => m.id), supplies: [],
      });
      for (const title of h.words.parts?.[name] ?? []) await call(p, 'POST', '/chores/' + chore.body.id + '/subtasks', { title });
    }]);
  }
}

const more = (words, title) => title + pick(['', '', ' (' + words.tags[0] + ')', ' 2.0']);
async function recipe(h, title, i) {
  const p = pick(h.members);
  const feast = h.feast?.title === title;
  const n = feast ? h.feast.lines : int(5, 13);
  const body = {
    group_id: h.id, visibility: 'household', title, servings: feast ? 8 : pick([2, 4, 4, 6]),
    description: i % 3 ? '' : h.words.step[2], prep_time: int(1, 6) * 5, cook_time: feast ? 210 : int(1, 9) * 5,
    tags: some(h.words.tags, int(0, 2)), image_url: i % 4 === 3 ? '' : photos + '/' + String(i % 12).padStart(2, '0') + '.jpg',
    source_url: i % 2 ? 'https://example.org/' + i : '',
    ingredients: some(h.words.groceries.filter((x) => !notFood.test(x)), n).map((name, j) => {
      const [q, unit] = pick([[250, 'g'], [2, ''], [1, 'EL'], [200, 'ml'], [3, ''], [0.5, 'TL'], [1.5, 'kg']]);
      return { name, quantity: String(q), unit, ...(feast ? { section: ['Beize', 'Braten', 'Klöße', 'Rotkohl'][Math.floor(j / 10)] } : {}), ...(j === 2 ? { note: 'fein gehackt' } : {}) };
    }),
    steps: (feast ? [...h.words.step, ...h.words.step, ...h.words.step, ...h.words.step] : h.words.step).map((description) => ({ description })),
  };
  const r = await call(p, 'POST', '/recipes', body);
  if (r.ok) h.recipes.push({ id: r.body.id, title, i });
}

async function day(h, d) {
  const w = h.words;
  const week = Math.floor((d + 425) / 7);
  const shop = h.open.find((l) => l.how.shop);
  const people = h.members.filter((p) => !p.guest);

  // Morning: the household writes things down.
  await at(d, '07:' + int(10, 50));
  await morning(h, d);
  for (const due of h.waiting.filter((x) => x[0] <= d + 425)) await due[1]();
  h.waiting = h.waiting.filter((x) => x[0] > d + 425);
  if (!h.members.length) return;
  if (shop) await add(pick(h.members), shop, some(w.groceries, d > -4 ? int(3, 7) : int(1, 5)));
  if (shop && d === -1) await add(pick(h.members), shop, [w.groceries[0]]);
  for (const [on, description, amount] of h.once) if (on === d) await expense(h, d, description, amount, { who: h.members });
  for (const [on, description, amount, currency, rate] of h.abroad) if (on === d) await expense(h, d, description, amount, { currency, rate });
  if (h.away && d === -1) {
    const p = h.members.find((m) => m.name === h.away[0]);
    await call(p, 'PUT', '/chores/away', { group_id: h.id, starts_on: dayOf(h.away[1]), ends_on: dayOf(h.away[2]) });
  }
  if ((d + 425) % 12 === 9 && h.recipes.length < w.recipes.length) await recipe(h, w.recipes[h.recipes.length], h.recipes.length);
  if (h.feast && d === -30) await recipe(h, h.feast.title, 2);

  // Afternoon: shopping, bills, notes.
  await at(d, '17:' + int(10, 55));
  if (shop && (d + 425) % 3 === 1 && d < -3) {
    const p = pick(people);
    const taken = shop.open.filter(() => chance(0.86));
    if (taken.length) await tick(p, shop, taken);
    await expense(h, d, pick(w.shops), int(1200, 9800), { category: 'groceries', payer: p, notes: chance(0.4) ? some(w.groceries, 5).map((n) => n.slice(0, 20) + ' ' + (int(79, 899) / 100).toFixed(2)).join('\n') : '' });
    if (chance(0.5) && d < -2) await call(p, 'POST', '/lists/' + shop.id + '/items/clear', { only_checked: true });
  }
  if (chance(h.members.length > 3 ? 0.42 : 0.25)) await expense(h, d, pick(w.expenses), price(), { category: pick([undefined, 'household', 'dining', 'entertainment', 'transport', 'health']) });
  const keep = Math.max(1, Math.round(425 / (h.notes * 1.6)));
  if ((d + 425) % keep === 2) {
    const p = pick(h.members);
    const words = h.noted < w.notes.length ? w.notes[h.noted] : pick(w.notes);
    h.noted++;
    const linked = chance(0.12) && shop ? { linked_entity_type: 'list', linked_entity_id: shop.id } : {};
    const remind = chance(0.1) || d === 0 ? { remind_at: wall(d + 2, '09:00').toISOString() } : {};
    const r = await call(p, 'POST', '/pinwall/posts', { group_id: h.id, content: words, ...linked, ...remind, color: pick(['yellow', 'blue', 'pink', 'green']) });
    if (r.ok) h.pinned.push([p, r.body.id]);
    else if (r.status === 400) {
      const again = await call(p, 'POST', '/pinwall/posts', { group_id: h.id, content: words });
      if (again.ok) h.pinned.push([p, again.body.id]);
    }
    while (h.pinned.length > h.notes) { const [q, id] = h.pinned.shift(); await call(q, 'DELETE', '/pinwall/posts/' + id + '?group_id=' + h.id); }
  }

  // Evening: chores, dinner, settling up.
  await at(d, '20:' + int(10, 50));
  const turns = await call(h.members[0], 'GET', '/chores/current?limit=100&group_id=' + h.id);
  for (const t of turns.body ?? []) {
    const due = t.pending_assignment;
    if (!due || new Date(due.due_date) > now() || !chance(d < -4 ? 0.7 : 0.45)) continue;
    const who = h.members.find((m) => m.id === due.user_id) ?? pick(h.members);
    await call(who, 'POST', '/chores/' + t.chore.id + '/complete', {});
    const other = pick(h.members);
    if (other !== who && chance(0.3)) await call(other, 'PUT', '/chores/' + t.chore.id + '/turns/' + due.id + '/thanks');
  }
  if (h.recipes.length > 3 && d > -150) {
    if (week !== h.plannedWeek) {
      h.plannedWeek = week;
      const base = some(h.recipes, 4);
      for (let i = 1; i <= 6; i++) {
        if (chance(0.15)) continue;
        // Three dinners of the coming week are there twice.
        const twice = d > -7;
        const kind = i === 5 ? { kind: 'leftovers', recipe_id: base[0].id } : i === 6 ? { kind: 'out', note: pick(w.out) } : { recipe_id: (twice ? base[i % 3] : base[i % 4]).id, servings: h.members.length };
        await call(pick(people), 'POST', '/meal-plans', { group_id: h.id, date: dayOf(d + i), slot: 'dinner', ...kind, ...(chance(0.5) ? { cook_user_id: pick(people).id } : {}) });
        if (twice && i < 4) await call(pick(people), 'POST', '/meal-plans', { group_id: h.id, date: dayOf(d + i), slot: 'dinner', recipe_id: base[(i + 1) % 3].id, servings: 2 });
      }
    }
    if (chance(0.4)) await call(pick(people), 'POST', '/recipes/' + pick(h.recipes).id + '/cooks', { id: randomUUID(), group_id: h.id, servings: 4 });
  }
  if ((d + 425) % 44 === 40 || d === -2) {
    const sums = await call(people[0], 'GET', '/finance/summary?group_id=' + h.id);
    for (const [i, s] of (sums.body?.reimbursements ?? []).entries()) {
      if (d === -2 && i > 1) break;
      const from = h.members.find((m) => m.id === s.from_user_id);
      const to = h.members.find((m) => m.id === s.to_user_id);
      if (!from || !to) continue;
      const pay = await call(from, 'POST', '/finance/settlements', { group_id: h.id, from_user_id: from.id, to_user_id: to.id, amount: d === -2 ? Math.min(s.amount, 5000) : s.amount });
      if (pay.ok && d !== -2) await call(to, 'POST', '/finance/settlements/' + pay.body.id + '/confirm');
    }
  }
}

// ---------------------------------------------------------------------------

for (const h of homes) Object.assign(h, { members: [], open: [], waiting: [], recipes: [], pinned: [], noted: 0 });
const began = Date.now();
for (let d = -days; d <= 0; d++) {
  await at(d, '00:02');
  await job('chore-scheduler');
  await at(d, '09:01');
  for (const name of ['recurring-expense', 'chore-reminder', 'weekly-summary', 'member-stays', 'pinwall-reminder', 'list-reminder']) await job(name);
  for (const h of homes) await day(h, days < 425 && d === -days ? -425 : d);
  await at(d, '21:40');
  for (const name of ['list-notification-digest', 'activity-notification-digest']) await job(name);
  for (const h of homes) if (d === (h.unread > 40 ? -34 : -12)) for (const p of h.members) await call(p, 'PATCH', '/notifications/read-all');
  if ((d + days) % 30 === 0) console.log('day', d, Math.round((Date.now() - began) / 1000) + ' s');
}
await setClock(new Date());

// The last things, as of now.
for (const h of homes) {
  const viewer = h.members.find((m) => m.name === h.viewer);
  const cookbooks = [h.words.tags[0], h.words.tags[2], h.name];
  for (const [i, name] of cookbooks.entries()) {
    const c = await call(viewer, 'POST', '/collections', { name, group_id: h.id });
    if (c.ok) for (const r of h.recipes.filter((_, j) => j % 3 === i)) await call(viewer, 'POST', '/collections/' + c.body.id + '/recipes', { recipe_id: r.id });
  }
  for (const [i, p] of h.members.filter((m) => !m.guest).slice(0, 3).entries()) {
    const c = await call(p, 'POST', '/calendar/external/connections', { kind: 'device', name: 'Telefon', device_id: randomUUID() });
    if (!c.ok) continue;
    const id = c.body.id ?? c.body.connection?.id;
    const events = [['Zahnarzt', 1, 9, 1], ['Yoga', 2, 18, 1.5], ['Nachtschicht', 4, 20, 10], ['Besuch bei Mama', 5, 10, 48], ['Sprint Planning mit dem ganzen Team in Raum 3.14', 3, 10, 2]].slice(i, i + 3);
    const s = await call(p, 'PUT', '/calendar/external/connections/' + id + '/device-sync', {
      calendars: [{ external_id: 'own', name: 'Kalender' }],
      events: events.map(([title, day, hour, long], j) => ({ calendar_external_id: 'own', external_uid: 'e' + j, starts_at: wall(day, hour + ':00').toISOString(), ends_at: new Date(wall(day, hour + ':00').getTime() + long * 36e5).toISOString(), all_day: false, title, source_private: false, free: false })),
    });
    const own = await call(p, 'GET', '/calendar/external/connections');
    const calendar = JSON.stringify(own.body).match(/"calendars":\[\{"id":"([0-9a-f-]{36})/)?.[1];
    if (calendar) await call(p, 'PUT', '/calendar/external/calendars/' + calendar + '/shares', { shares: [{ group_id: h.id, visibility: i === 1 ? 'busy' : 'details' }] });
  }
  if (h.second) {
    const g = await must(viewer, 'POST', '/groups', { name: h.second, currency: 'EUR', time_zone: h.zone });
    const list = await must(viewer, 'POST', '/lists', { group_id: g.id, name: 'Einkauf', type: 'shopping' });
    await call(viewer, 'POST', '/lists/' + list.id + '/items', { name: 'Kohle', quantity: 1 });
    await call(viewer, 'POST', '/expenses', { group_id: g.id, payer_id: viewer.id, amount: 12000, description: 'Anzahlung', currency: 'EUR', date: now().toISOString(), split_mode: 'equal', splits: [{ user_id: viewer.id }] });
    h.secondId = g.id;
  }
  const open = Number((await call(viewer, 'GET', '/notifications/unread-count')).text.match(/\d+/)?.[0]);
  console.log(h.key, 'unread', open, 'recipes', h.recipes.length, 'notes', h.pinned.length, 'members', h.members.length);
}
// Somebody new, with a household and nothing in it.
const fresh = await person('Mara', 'de');
const empty = (await must(fresh, 'POST', '/groups', { name: 'Zuhause', currency: 'EUR', time_zone: 'Europe/Berlin' })).id;

fs.writeFileSync(path.join(out, 'world.json'), JSON.stringify({
  lived: now().toISOString(), photos,
  households: [...homes.map((h) => ({
    key: h.key, id: h.id, name: h.name, second: h.secondId, viewer: h.members.find((m) => m.name === h.viewer),
    members: h.members, lists: h.open.map(({ id, name }) => ({ id, name })), recipes: h.recipes,
  })), ...homes.filter((h) => h.second).map((h) => ({ key: 'one', id: h.secondId, name: h.second, viewer: h.members.find((m) => m.name === h.viewer), members: [], lists: [], recipes: [] })),
  { key: 'empty', id: empty, name: 'Zuhause', viewer: fresh, members: [fresh], lists: [], recipes: [] }],
}, null, 1));
for (const [what, n] of Object.entries(refusals).sort((a, b) => b[1] - a[1]).slice(0, 12)) console.log('refused', n, what);
console.log('lived in', Math.round((Date.now() - began) / 1000), 's');
psql.stdin.end();
server.stop();
process.exit(0);
