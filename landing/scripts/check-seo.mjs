// Checks the built site (dist/) for what search engines and link previews read:
// one title and description per page, unique; one h1 and no skipped heading
// levels; the html lang; a self-referencing canonical; reciprocal hreflang with
// x-default; alt text on every image; Open Graph and Twitter tags with an
// existing 1200x630 image; JSON-LD that parses; internal links that answer 200;
// and a sitemap that lists every indexable page with the same alternates.
//   npm run build && node scripts/check-seo.mjs
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dist = path.join(path.dirname(fileURLToPath(import.meta.url)), "../dist");
const origin = "https://mitlist.me";
const problems = [];
const problem = (page, text) => problems.push(`${page}: ${text}`);

const htmlFiles = (dir) => fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
  const full = path.join(dir, entry.name);
  return entry.isDirectory() ? htmlFiles(full) : entry.name.endsWith(".html") ? [full] : [];
});
const urlOf = (file) => {
  const rel = path.relative(dist, file).split(path.sep).join("/");
  if (rel === "404.html") return null;
  return "/" + rel.replace(/index\.html$/, "");
};
const exists = (url) => {
  const clean = url.split("#")[0].split("?")[0];
  if (clean.endsWith("/")) return fs.existsSync(path.join(dist, clean, "index.html"));
  return fs.existsSync(path.join(dist, clean)) && fs.statSync(path.join(dist, clean)).isFile();
};
const attr = (tag, name) => tag.match(new RegExp(`\\s${name}="([^"]*)"`))?.[1];
const decode = (s) => s.replace(/&amp;/g, "&").replace(/&#39;/g, "'").replace(/&quot;/g, '"');
const meta = (html, key, value) => [...html.matchAll(/<meta [^>]*>/g)].map((m) => m[0]).filter((tag) => attr(tag, key) === value).map((tag) => decode(attr(tag, "content") ?? ""));
const pngSize = (file) => { const b = fs.readFileSync(file); return [b.readUInt32BE(16), b.readUInt32BE(20)]; };

const pages = new Map();
for (const file of htmlFiles(dist)) {
  const html = fs.readFileSync(file, "utf8");
  const url = urlOf(file);
  const page = url ?? "404";
  const titles = [...html.matchAll(/<title>([^<]*)<\/title>/g)].map((m) => decode(m[1]));
  const descriptions = meta(html, "name", "description");
  const robots = meta(html, "name", "robots")[0] ?? "";
  const indexable = url !== null && !robots.includes("noindex");
  const canonical = [...html.matchAll(/<link rel="canonical" href="([^"]*)"/g)].map((m) => m[1]);
  const hreflang = [...html.matchAll(/<link rel="alternate" hreflang="([^"]*)" href="([^"]*)"/g)].map((m) => [m[1], m[2]]);
  const lang = html.match(/<html lang="([^"]*)"/)?.[1];
  pages.set(page, { url, html, titles, descriptions, indexable, canonical, hreflang, lang });

  if (titles.length !== 1) problem(page, `${titles.length} titles`);
  else if (titles[0].length < 20 || titles[0].length > 65) problem(page, `title is ${titles[0].length} characters: ${titles[0]}`);
  if (descriptions.length !== 1) problem(page, `${descriptions.length} meta descriptions`);
  else if (descriptions[0].length < 50 || descriptions[0].length > 165) problem(page, `description is ${descriptions[0].length} characters`);
  if (!lang) problem(page, "no html lang");

  const headings = [...html.matchAll(/<h([1-6])[\s>]/g)].map((m) => Number(m[1]));
  if (headings.filter((level) => level === 1).length !== 1) problem(page, `${headings.filter((l) => l === 1).length} h1`);
  headings.forEach((level, i) => { if (i && level > headings[i - 1] + 1) problem(page, `heading jumps from h${headings[i - 1]} to h${level}`); });

  for (const img of html.matchAll(/<img [^>]*>/g)) {
    const alt = attr(img[0], "alt");
    if (alt === undefined) problem(page, `image without alt: ${attr(img[0], "src")}`);
    else if (alt === "" && !/aria-hidden="true"/.test(img[0])) problem(page, `empty alt on a visible image: ${attr(img[0], "src")}`);
  }

  if (indexable) {
    if (canonical.length !== 1) problem(page, `${canonical.length} canonicals`);
    else if (canonical[0] !== origin + url) problem(page, `canonical ${canonical[0]} is not this page`);
    const og = Object.fromEntries(["og:title", "og:description", "og:url", "og:image", "og:image:alt", "og:locale"].map((key) => [key, meta(html, "property", key)[0]]));
    for (const [key, value] of Object.entries(og)) if (!value) problem(page, `no ${key}`);
    if (og["og:url"] && og["og:url"] !== origin + url) problem(page, "og:url is not the canonical");
    if (og["og:image"]) {
      const image = path.join(dist, new URL(og["og:image"]).pathname);
      if (!fs.existsSync(image)) problem(page, `og:image missing: ${og["og:image"]}`);
      else { const [w, h] = pngSize(image); if (w !== 1200 || h !== 630) problem(page, `og:image is ${w}x${h}`); }
    }
    for (const key of ["twitter:card", "twitter:title", "twitter:description", "twitter:image"]) if (!meta(html, "name", key)[0]) problem(page, `no ${key}`);
  }

  for (const script of html.matchAll(/<script type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/g)) {
    try { JSON.parse(script[1]); } catch (error) { problem(page, `JSON-LD does not parse: ${error.message}`); }
  }

  for (const link of html.matchAll(/<a [^>]*href="(\/[^"]*)"/g)) {
    const href = decode(link[1]);
    if (href.startsWith("//")) continue;
    if (!exists(href)) problem(page, `link to ${href} does not answer 200`);
    const hash = href.split("#")[1];
    if (hash && href.split("#")[0] === (url ?? "") && !html.includes(`id="${hash}"`)) problem(page, `no #${hash} on the page`);
  }
}

// hreflang: every alternate exists, lists this page back, and there is one x-default.
for (const [page, info] of pages) {
  if (!info.hreflang.length) continue;
  const languages = info.hreflang.map(([language]) => language);
  if (!languages.includes("x-default")) problem(page, "hreflang without x-default");
  if (!info.hreflang.some(([, href]) => href === origin + info.url) && !info.hreflang.some(([language, href]) => language === "x-default" && href === origin + info.url)) problem(page, "hreflang does not include the page itself");
  for (const [language, href] of info.hreflang) {
    const target = pages.get(new URL(href).pathname);
    if (!target) { problem(page, `hreflang ${language} points at ${href}, not a page`); continue; }
    if (language !== "x-default" && target.lang !== language) problem(page, `hreflang ${language} points at a page in ${target.lang}`);
    if (!target.hreflang.some(([, back]) => back === origin + info.url)) problem(page, `${href} does not link back with hreflang`);
  }
}

// Unique titles and descriptions.
for (const field of ["titles", "descriptions"]) {
  const seen = new Map();
  for (const [page, info] of pages) {
    // The x-default page (/ or /mobile-beta/) is the English page that picks a language.
    if (!info.indexable || info.hreflang.some(([language, href]) => language === "x-default" && href === origin + info.url)) continue;
    const value = info[field][0];
    if (seen.has(value)) problem(page, `same ${field.slice(0, -1)} as ${seen.get(value)}`); else seen.set(value, page);
  }
}

// Sitemap: every indexable page, nothing else, same alternates as the pages say.
const sitemap = fs.readFileSync(path.join(dist, "sitemap.xml"), "utf8");
const listed = new Map([...sitemap.matchAll(/<url><loc>([^<]*)<\/loc>(.*?)<\/url>/g)].map((m) => [new URL(m[1]).pathname, [...m[2].matchAll(/hreflang="([^"]*)" href="([^"]*)"/g)].map((x) => [x[1], x[2]])]));
for (const [page, info] of pages) {
  if (!info.indexable) continue;
  if (!listed.has(info.url)) { problem(page, "not in the sitemap"); continue; }
  const want = info.hreflang.map((x) => x.join(" ")).sort().join(",");
  const have = listed.get(info.url).map((x) => x.join(" ")).sort().join(",");
  if (want !== have) problem(page, "sitemap alternates differ from the page's hreflang");
}
for (const url of listed.keys()) if (!pages.get(url)?.indexable) problem("sitemap", `lists ${url}, not an indexable page`);
if (!/Sitemap: https:\/\/mitlist\.me\/sitemap\.xml/.test(fs.readFileSync(path.join(dist, "robots.txt"), "utf8"))) problem("robots.txt", "no Sitemap line");

console.log(`${pages.size} pages checked`);
if (problems.length) { console.log(problems.join("\n")); process.exit(1); }
console.log("no problems");
