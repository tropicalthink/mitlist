import type { SiteLanguage } from "./site";
import { versioned } from "./versioned";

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

export const screenSize = { width: 680, height: 1472 } as const;

export function screen(language: SiteLanguage, name: ScreenName) {
  return {
    light: versioned(`/screens/${language}/${name}-light.webp`),
    dark: versioned(`/screens/${language}/${name}-dark.webp`),
  };
}
