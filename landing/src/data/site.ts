export const supportedLanguages = ["en", "de", "es", "fr", "nl"] as const;

export type SiteLanguage = (typeof supportedLanguages)[number];

export const languageNames: Record<SiteLanguage, string> = {
  en: "English",
  de: "Deutsch",
  es: "Español",
  fr: "Français",
  nl: "Nederlands",
};

export const site = {
  origin: "https://mitlist.me",
  appUrl: "https://app.mitlist.me",
  apiUrl: "https://api.mitlist.me/api/v1",
  mobileBetaPath: "/mobile-beta/",
  playStoreUrl: "https://play.google.com/store/apps/details?id=me.mitlist",
  testFlightUrl: "https://testflight.apple.com/join/dy8Gm4Fj",
  feedbackUrl: "https://feedback.mitlist.me",
  repositoryUrl: "https://github.com/tropicalthink/mitlist",
  selfHostInstall: "curl -fsSL https://mitlist.me/install.sh | sh",
  selfHostComposeUrl: "https://github.com/tropicalthink/mitlist/releases/latest/download/compose.yaml",
  selfHostingGuideUrl: "https://github.com/tropicalthink/mitlist/blob/HEAD/docs/SELF_HOSTING.md",
  price: {
    freeMembers: 4,
    monthlyEuro: "3.99",
    yearlyEuro: "29.99",
  },
  contact: {
    general: "hi@mitlist.me",
    support: "support@mitlist.me",
    privacy: "privacy@mitlist.me",
    legal: "legal@mitlist.me",
    security: "security@mitlist.me",
  },
  analytics: {
    cloudflareToken: "cd937df3e2e24407a59ff8f4fe7d5fcf",
  },
} as const;

/** The line under the name (brand/README.md, D-118). German, Spanish, French and Dutch are drafts until the owner says yes. */
export const line: Record<SiteLanguage, string> = {
  en: "The trick to living together.",
  de: "Der Trick fürs Zusammenleben.",
  es: "El truco para convivir.",
  fr: "L’astuce pour vivre ensemble.",
  nl: "De truc van samenwonen.",
};

/** Privacy policy and terms exist in English and German (binding); other languages link the English text. */
export const privacyPath = (language: SiteLanguage) => (language === "de" ? "/datenschutz/" : "/privacy/");
export const termsPath = (language: SiteLanguage) => (language === "de" ? "/agb/" : "/terms/");

/** Open Graph locale per page language. */
export const ogLocale: Record<SiteLanguage, string> = {
  en: "en_US",
  de: "de_DE",
  es: "es_ES",
  fr: "fr_FR",
  nl: "nl_NL",
};

/** The localized pages at [path] in every language, for hreflang. */
export function localizedAlternates(path = "") {
  return supportedLanguages.map((language) => ({ language, path: localizedPath(language, path) }));
}

/** English has no prefix (/, /hosting/), so each text has one address; the others are /{language}/…. */
export function localizedPath(language: SiteLanguage, path = "") {
  const slug = path.replace(/^\/|\/$/g, "");
  return `${language === "en" ? "" : `/${language}`}/${slug ? `${slug}/` : ""}`;
}

/** The languages with pages of their own under /{language}/. */
export const prefixedLanguages = supportedLanguages.filter((language) => language !== "en");
