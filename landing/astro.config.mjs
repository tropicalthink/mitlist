// @ts-check
import { defineConfig } from 'astro/config';

// https://astro.build/config
// Cloudflare Pages serves /hosting/index.html at /hosting/ and redirects
// /hosting there, so every page URL ends in a slash: canonicals, hreflang,
// the sitemap and links all point at the address that answers 200.
export default defineConfig({
  site: 'https://mitlist.me',
  trailingSlash: 'always',
  // The styles come with the page: no second trip before the first paint.
  build: { inlineStylesheets: 'always' },
});
