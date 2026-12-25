// Films the app for film.html: seq/<name>/0001.png ... (sixty a second) and presses.json.
//   ./stage.sh up && ./stage.sh seed && STAGE=... OUT=... node plates.mjs
// One evening and one shop in the made-up household, in order: what a scene
// changes is there in the next. Lea's phone (blue ink), Jonas's (orange), Mira's (yellow).
import { call, items, PRICES } from './api.mjs'
import { close, open, out, Phone, roll, sleep, stage } from './phone.mjs'

const list = '/lists/' + stage.lists.shop
const phone = async (name, o) => (await new Phone(name, o).start()).signIn()
/** Opens [where] with nothing in the bell. [on] keeps the list of what is on screen, to find things by name. */
const visit = async (p, on, where) => { await call(p.name, 'PATCH', '/notifications/read-all', {}); await p.reads(on, where) }
const dinners = async (p) => { await visit(p, false, '/recipes'); await p.touch(195, 107); await sleep(4000) }
const second = (s) => Math.round(s * 60)

export const scenes = {
  /** The paper is read, line by line, and goes on the list. */
  async scan(P) {
    const lea = (P.Lea ??= await phone('Lea'))
    await lea.camera(out + '/stage/list.jpg')
    // Once without the camera running: the reader is fetched and warm after it.
    await lea.go(list); await sleep(5000)
    await lea.tap('Scan list', { kind: 'button' }); await lea.tap('Take a photo', { kind: 'button' })
    await lea.see(/^Add 7 items/, { ms: 60000 })
    await lea.tap('Back', { kind: 'button' }); await sleep(1500)
    // The lines of that first try would be offered again.
    await lea.go('/home'); await sleep(4000); await lea.js("Object.keys(localStorage).filter((k) => k.includes('scan_unfinished:')).forEach((k) => localStorage.removeItem(k))")
    await visit(lea, false, list)
    await lea.touch(358, 80); await sleep(1200); await lea.touch(195, 712)
    await sleep(900); await lea.hold(); await lea.js('__film.pace = 200')
    await roll([[lea, 'read']], second(5.5))
    await roll([[lea, 'added']], second(4), { 20: (press) => press(lea, [195, 780]) })
    await lea.release(); await lea.js('__film.pace = 0')
  },

  /** The week's dinners: what is missing goes on the list, and drops in on Lea's phone. */
  async week(P) {
    const jonas = (P.Jonas ??= await phone('Jonas')), lea = (P.Lea ??= await phone('Lea'))
    await dinners(jonas)
    await jonas.plate('try/week-start', true)
    // Her phone has seen the week's dinners too, so it can say what a line is for.
    await dinners(lea); await visit(lea, false, list)
    await roll([[jonas, 'week'], [lea, 'arrive']], second(8), { 30: (press) => press(jonas, [246, 143]), 150: (press) => press(jonas, [195, 772]) })
    await jonas.release(); await lea.release()
  },

  /** In the shop: two phones on one list, each tick in the ink of whoever drew it, on both. Then the shop is split. */
  async shop(P) {
    const lea = (P.Lea ??= await phone('Lea')), jonas = (P.Jonas ??= await phone('Jonas'))
    for (const i of await items('shop')) if (PRICES[i.name]) await call('Jonas', 'PATCH', list + '/items/' + i.id, { price_cents: PRICES[i.name], checked: false })
    await dinners(lea); await visit(lea, true, list); await dinners(jonas)
    // Money has been open before, so it counts up from the balance it last showed.
    await visit(jonas, true, '/money'); await jonas.tap(/^Lists/, { kind: 'button' }); await sleep(2500); await jonas.tap(/^Groceries/); await sleep(4000)
    // A line that was ticked folds away after about a second. Nobody presses below one that is about to.
    const seen = new Map()
    const tick = (p, name) => async (press, now) => {
      const all = await p.all(), line = all.find((e) => e.text.startsWith('Mark ' + name + ' as checked'))
      if (!line) return 'wait'
      let folding = false
      for (const e of all) if (/^Mark .* as unchecked/.test(e.text) && e.y < line.y) { const k = p.name + e.text; if (!seen.has(k)) seen.set(k, now); if (now - seen.get(k) > 40) folding = true }
      if (folding) return 'wait'
      await press(p, new RegExp('^Mark ' + name + ' as checked'))
    }
    await roll([[jonas, 'shop-jonas'], [lea, 'shop-lea']], second(13.4), {
      20: tick(jonas, 'Butter'), 95: tick(lea, 'Eggs'), 215: tick(jonas, 'Apples'), 250: tick(lea, 'Dish soap'), 300: tick(jonas, 'Olive oil'), 330: tick(lea, 'Gnocchi'),
      365: tick(jonas, 'Chocolate'), 385: tick(lea, 'Feta'), 415: tick(jonas, 'Cherry tomatoes'), 440: tick(lea, 'Bread'), 465: tick(jonas, 'Mozzarella'), 490: tick(lea, 'Spaghetti'),
      610: tick(jonas, 'Lemons'),
    })
    if ((await items('shop')).some((i) => !(i.is_checked ?? i.checked))) throw new Error('something is still open')
    await roll([[jonas, 'split']], second(6), { 24: (press) => press(jonas, 'Split it'), 110: (press) => press(jonas, [22, 28]), 150: (press) => press(jonas, [273, 792]) })
    await lea.release(); await jonas.release()
  },
  /** A chore is ticked, and it is somebody else's turn. */
  async chores(P) {
    const mira = (P.Mira ??= await phone('Mira'))
    await visit(mira, false, '/chores')
    await roll([[mira, 'chores']], second(5.5), { 40: (press) => press(mira, [38, 287]) })
    await mira.release()
  },
  /** What lies on the table at the end. */
  async end(P) {
    const lea = (P.Lea ??= await phone('Lea')), sam = (P.Sam ??= await phone('Sam'))
    await visit(sam, false, '/home'); await sleep(4000); await sam.plate('sam-home'); await sam.touch(266, 28); await sleep(4000); await sam.plate('sam-pinwall')
    await visit(lea, false, '/calendar'); await lea.touch(361, 131); await sleep(1500); await lea.touch(361, 28); await sleep(2500); await lea.plate('lea-calendar')
    const jonas = (P.Jonas ??= await phone('Jonas')), mira = (P.Mira ??= await phone('Mira'))
    await visit(jonas, false, '/money'); await jonas.plate('jonas-money'); await visit(mira, false, '/chores'); await mira.plate('mira-chores')
  },
}

if (process.argv[1].endsWith('plates.mjs')) {
  await open()
  const only = process.argv.slice(2), P = {}
  try { for (const [name, scene] of Object.entries(scenes)) if (!only.length || only.includes(name)) await scene(P) } finally { await close() }
}
