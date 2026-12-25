// The stage's own API, for what happens between two shots.
import { stage } from './phone.mjs'
const tokens = {}
export async function call(who, method, path, body) {
  const p = stage.people.find((x) => x.first_name === who)
  const ask = (path, method, body, token) => fetch(stage.base + '/api/v1' + path, { method, headers: { 'content-type': 'application/json', ...(token && { authorization: 'Bearer ' + token }) }, body: body && JSON.stringify(body) })
  tokens[p.email] ??= (await (await ask('/auth/login', 'POST', { email: p.email, password: p.password })).json()).access_token
  const r = await ask(path, method, body, tokens[p.email]), text = await r.text()
  if (!r.ok) throw new Error(method + ' ' + path + ' ' + r.status + ' ' + text.slice(0, 200))
  return text ? JSON.parse(text) : undefined
}
export const items = async (list) => { const r = await call('Mira', 'GET', '/lists/' + stage.lists[list] + '/items'); return Array.isArray(r) ? r : r.items ?? r.data }
export const PRICES = { Eggs: 429, Butter: 259, Bread: 380, Apples: 299, 'Olive oil': 749, 'Dish soap': 195, Chocolate: 279, Gnocchi: 398, 'Cherry tomatoes': 498, Mozzarella: 258, Feta: 229, Spaghetti: 149, Lemons: 119 }
