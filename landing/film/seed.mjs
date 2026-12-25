// Fills a throwaway mitlist with a made-up household, through its own API.
//   node seed.mjs [http://localhost:8791]   -> stage.json (sign-ins and ids, kept outside git)
// Everyone here is invented. Never point it at a server people use.
import { writeFileSync } from 'node:fs'

const base = process.argv[2] ?? 'http://localhost:8791'
if (/mitlist\.me|mohamad\.dev/.test(base)) throw new Error('Only for a throwaway server.')
const out = process.env.STAGE ?? 'stage.json'
const run = Date.now().toString(36)
const password = 'film-' + run + '-Household'

async function call(method, path, body, who) {
  const r = await fetch(base + '/api/v1' + path, {
    method,
    headers: { 'content-type': 'application/json', 'accept-language': 'en', ...(who && { authorization: 'Bearer ' + who.token }) },
    body: body && JSON.stringify(body),
  })
  const text = await r.text()
  if (!r.ok) throw new Error(method + ' ' + path + ' ' + r.status + ' ' + text.slice(0, 300))
  return text ? JSON.parse(text) : undefined
}
/** Household midnight, or an hour of the day, [days] from today. */
const day = (days, hour = 0) => { const d = new Date(); d.setHours(hour, 0, 0, 0); d.setDate(d.getDate() + days); return d }
const date = (days) => { const d = day(days, 12); return [d.getFullYear(), String(d.getMonth() + 1).padStart(2, '0'), String(d.getDate()).padStart(2, '0')].join('-') }

// The app gives a household's colours out in the order of the ids, so the names
// follow the ids: Mira is yellow, Jonas orange, Sam green, Lea blue, as on the site.
const people = []
for (let i = 0; i < 4; i++) {
  const email = 'p' + i + '.' + run + '@example.com'
  const made = await call('POST', '/auth/register', { email, password, first_name: 'New', last_name: 'Person' })
  const session = made.access_token ? made : await call('POST', '/auth/login', { email, password })
  const who = { email, password, token: session.access_token }
  who.id = (session.user ?? await call('GET', '/auth/me', undefined, who)).id
  people.push(who)
}
people.sort((a, b) => (a.id < b.id ? -1 : 1))
for (const [i, [first_name, last_name]] of [['Mira', 'Brandt'], ['Jonas', 'Weber'], ['Sam', 'Okafor'], ['Lea', 'Kim']].entries()) {
  people[i].first_name = first_name
  await call('PATCH', '/auth/me', { first_name, last_name }, people[i])
}
const [mira, jonas, sam, lea] = people
const home = await call('POST', '/groups', { name: 'Linden 14', currency: 'EUR', time_zone: 'Europe/Berlin' }, mira)
for (const who of [jonas, sam, lea]) {
  const invite = await call('POST', '/groups/' + home.id + '/members', { role: 'member' }, mira)
  await call('POST', '/groups/join', { code: invite.code }, who)
}
const group_id = home.id
const all = people.map((x) => x.id)

// Lists
const lists = {}
const list = async (key, name, items, who = mira, type = 'shopping') => {
  lists[key] = (await call('POST', '/lists', { group_id, name, type }, who)).id
  for (const [name, quantity, unit, by, note, price_cents] of items) {
    await call('POST', '/lists/' + lists[key] + '/items', { name, quantity: quantity ?? 0, unit: unit ?? '', note: note ?? '', ...(price_cents && { price_cents }) }, by ?? who)
  }
}
await list('trip', 'Cabin weekend', [['Sleeping bags', 4], ['Head torch'], ['Board games'], ['Firewood', 2, 'bags', sam]], sam, 'todo')
await list('drug', 'Drugstore', [['Toothpaste', 2], ['Dishwasher tabs'], ['Shampoo', 1, '', lea]], lea)
await list('shop', 'Groceries', [], mira)

// Recipes and the week's dinners
const recipes = {}
const recipe = async (key, name, servings, minutes, lines, steps, who = mira) => {
  recipes[key] = (await call('POST', '/recipes', {
    group_id, visibility: 'household', title: name, servings, total_time: minutes,
    ingredients: lines.map((raw_text) => ({ raw_text })), steps: steps.map((description) => ({ description })),
  }, who)).id
}
await recipe('gnocchi', 'Tomato gnocchi bake', 4, 35, ['800 g gnocchi', '400 g cherry tomatoes', '2 balls mozzarella', 'olive oil'], ['Tip everything into a dish.', 'Bake for 25 minutes until the cheese bubbles.'], lea)
await recipe('shakshuka', 'Shakshuka', 4, 30, ['6 eggs', '600 g cherry tomatoes', '150 g feta', 'olive oil'], ['Cook the tomatoes down.', 'Crack in the eggs, cover, and crumble the feta over it.'], sam)
await recipe('pasta', 'Lemon butter pasta', 4, 20, ['500 g spaghetti', '2 lemons', 'butter'], ['Cook the spaghetti.', 'Toss with butter and lemon.'], mira)
await recipe('curry', 'Red lentil curry', 4, 30, ['300 g red lentils', '1 can coconut milk', '1 onion', '2 tbsp curry paste', '1 lime'], ['Soften the onion.', 'Stir in the curry paste, lentils and coconut milk.', 'Simmer for 20 minutes and finish with lime.'])
await recipe('tacos', 'Black bean tacos', 4, 25, ['2 cans black beans', '8 corn tortillas', '2 avocados', '1 red cabbage'], ['Warm the beans with cumin.', 'Fill the tortillas.'], sam)
await recipe('soup', 'Roasted pumpkin soup', 4, 45, ['1 hokkaido pumpkin', '2 carrots', '1 onion', '200 ml cream'], ['Roast the pumpkin and carrots.', 'Blend, and stir in the cream.'], jonas)

const cooks = { gnocchi: lea, shakshuka: sam, pasta: mira, curry: mira, tacos: sam, soup: jonas }
const meal = (days, key, who) => call('POST', '/meal-plans', { group_id, date: date(days), slot: 'dinner', recipe_id: recipes[key], servings: 4, cook_user_id: cooks[key].id }, who ?? cooks[key])
await meal(0, 'gnocchi'); await meal(1, 'shakshuka'); await meal(3, 'pasta')
await call('POST', '/meal-plans', { group_id, date: date(2), slot: 'dinner', kind: 'out', note: 'Lea’s birthday' }, lea)
await call('POST', '/meal-plans', { group_id, date: date(4), slot: 'dinner', kind: 'leftovers', recipe_id: recipes.pasta }, mira)
await meal(-1, 'soup'); await meal(-2, 'curry')

// Money
const spend = (who, amount, description, category, days, hour = 18) => call('POST', '/expenses', { group_id, payer_id: who.id, amount, base_amount: amount, fx_rate: 1, description, category, currency: 'EUR', notes: '', date: day(days, hour).toISOString(), split_user_ids: all, split_mode: 'equal' }, who)
await spend(jonas, 5480, 'Electricity', 'utilities', -20)
await spend(lea, 3995, 'Internet', 'utilities', -16)
await spend(sam, 6240, 'Groceries', 'groceries', -9)
await spend(mira, 2860, 'Pizza night', 'dining', -6, 21)
await spend(jonas, 1790, 'Light bulbs', 'household', -4)
await spend(lea, 4320, 'Groceries', 'groceries', -2)

// Chores: whose turn it is goes round
const chore = (name, frequency, order, days, who, effort = 2, period_config = []) => call('POST', '/chores', { group_id, name, frequency, period_interval: 1, period_config, rotation_type: 'fixed', assignment_type: 'round-robin', assignment_config: order.map((x) => x.id), start_date: day(days - 7, 9).toISOString(), track_date_only: true, rollover: true, is_active: true, effort }, who)
await chore('Take out the bins', 'weekly', [mira, jonas, sam, lea], 0, mira, 1)
await chore('Clean the bathroom', 'weekly', [lea, mira, jonas, sam], 1, lea, 3)
await chore('Vacuum the hall', 'weekly', [jonas, sam, lea, mira], 2, jonas)
await chore('Water the plants', 'weekly', [sam, lea, mira, jonas], 2, sam, 1)
await chore('Mop the kitchen', 'weekly', [mira, sam, jonas, lea], 4, mira, 3)

for (const [who, content, color] of [[lea, 'Landlord comes Monday at 10 to look at the heating', 'yellow'], [sam, 'Cabin is booked!! Friday to Sunday', 'green']]) {
  await call('POST', '/pinwall/posts', { group_id, content, color }, who).catch(() => call('POST', '/pinwall/posts', { group_id, content }, who))
}
for (const who of people) await call('PATCH', '/notifications/read-all', {}, who)
writeFileSync(out, JSON.stringify({ base, group_id, lists, recipes, people: people.map(({ token, ...x }) => x) }, null, 1))
console.log('ready: ' + people.length + ' people, ' + Object.keys(recipes).length + ' recipes -> ' + out)
