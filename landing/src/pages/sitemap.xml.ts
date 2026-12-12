import { localizedAlternates, site } from "../data/site";

type Entry = { path: string; alternates?: { language: string; path: string }[]; xDefault?: string };

const group = (path: string, xDefault: string): Entry[] => {
  const alternates = localizedAlternates(path);
  return [xDefault, ...alternates.map((alternate) => alternate.path)].map((url) => ({ path: url, alternates, xDefault }));
};
const pair = (en: string, de: string): Entry[] => {
  const alternates = [{ language: "en", path: en }, { language: "de", path: de }];
  return [en, de].map((path) => ({ path, alternates, xDefault: en }));
};

// Every indexable page; pages in several languages list each other, as their hreflang links do.
const entries: Entry[] = [
  ...group("", "/"),
  ...group("mobile-beta", "/mobile-beta/"),
  ...group("hosting", "/hosting/"),
  ...group("transparency", "/transparency/"),
  ...group("security", "/security/"),
  ...pair("/terms/", "/agb/"),
  ...pair("/privacy/", "/datenschutz/"),
  { path: "/impressum/" },
];

const url = (path: string) => new URL(path, site.origin).href;

export function GET() {
  const body = entries
    .map((entry) => {
      const links = entry.alternates
        ? [
            ...entry.alternates.map((alternate) => `<xhtml:link rel="alternate" hreflang="${alternate.language}" href="${url(alternate.path)}"/>`),
            `<xhtml:link rel="alternate" hreflang="x-default" href="${url(entry.xDefault!)}"/>`,
          ].join("")
        : "";
      return `<url><loc>${url(entry.path)}</loc>${links}</url>`;
    })
    .join("\n");
  return new Response(
    `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n${body}\n</urlset>\n`,
    { headers: { "Content-Type": "application/xml; charset=utf-8" } },
  );
}
