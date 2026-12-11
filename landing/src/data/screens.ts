import type { SiteLanguage } from "./site";

// Real app screens, rendered by frontend/test/zz_site_shots (SITE_SHOTS=1) and
// converted by scripts/screens.mjs into public/screens/<lang>/<name>-<theme>.webp.
export type ScreenName =
  | "list-before"
  | "list-after"
  | "money-receipt"
  | "money"
  | "chores-before"
  | "chores-after"
  | "meals"
  | "home"
  | "calendar";

// The app speaks these; Dutch pages show the English app until it has Dutch.
const appLanguages: readonly SiteLanguage[] = ["en", "de", "es", "fr"];

export const screenSize = { width: 680, height: 1472 } as const;

export function screen(language: SiteLanguage, name: ScreenName) {
  const lang = appLanguages.includes(language) ? language : "en";
  return {
    light: `/screens/${lang}/${name}-light.webp`,
    dark: `/screens/${lang}/${name}-dark.webp`,
  };
}
