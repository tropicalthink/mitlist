# Product

## Register

product

## Users

Flatmates and household members sharing a living space. They coordinate everyday domestic life together: splitting shopping lists, tracking shared expenses, dividing chores, and managing household meals and calendar. They use the app throughout the day in short bursts — checking what's due, marking things done, adding an item to the shopping list mid-errand.

## Product Purpose

Shared household coordination for lists, money, chores, and recipes. mitlist reduces the friction of living with other people: who owes what, what needs doing, what to buy. Success looks like a household that runs without anyone having to chase anyone else.

## Brand Personality

Direct, warm, practical, calm. No corporate polish, no gamification. The interface is quiet so the household's lists, chores and money are the loudest thing on screen: one strong orange, a brand face for titles, plain readable text for everything else. It feels like a shared notebook that works.

Its face is a red squirrel. The name, read as German, means "with a trick", and a squirrel that is being watched only pretends to bury its acorn and carries it off behind its back. The line is "The trick to living together." The squirrel is the icon, and inside the app it stands in three places only: the welcome screen, About, and one long wait. It never speaks, and it never decorates an empty or error state. An acorn means one thing everywhere: something given in thanks. One goes to a housemate for a chore they did, one stands beside the name of somebody who supports mitlist. Acorns are never added up or compared. The name is always written mitlist: lowercase, one word. The drawings and their rules are in `brand/README.md`.

## Anti-references

- **Generic Material Design**: Default blue-and-white Android look, no personality, indistinguishable from a thousand other apps.
- **Notion / Obsidian**: Too tool-like and monochromatic. mitlist is for people, not power users. It has warmth.
- **Pastel lifestyle apps**: Soft gradients, Instagram-aesthetic productivity, Any.do's prettiness. mitlist should feel grounded, not decorative.
- **Splitwise's look, not its structure.** For money, Splitwise's density (a flat list grouped by day) and its "Settle up" placement are the benchmark.

## Design Principles

1. **Disappear into the task.** The UI clears the path. One solid orange button per screen; everything else is outline or ghost. States are obvious, nothing competes for attention.
2. **Calm, not loud.** Sentence case everywhere. The heavy 2px border marks the primary button and at most one highlight card per screen; repeated things (expenses, chores, notifications, ingredients) are plain rows divided by hairlines. Money in the text font, its figures of one width; no monospace. Square containers, rounded chips and toggles.
3. **Decoration only where people are not reading or acting.** Warmth comes from copy, empty states and the colour system. Cork, tape and pins stay on the pinwall board.
4. **What's due, clearly.** Overdue chores, outstanding balances and unpurchased list items are scannable at a glance: about 16 list items fit on a phone screen, a household uses first names, and a screen opens on what needs attention.
5. **Short sessions, reliable state.** Users open the app mid-errand or while cooking. State persists, offline works, interactions are snappy.
6. **Fits every language and width.** Every date goes through the locale. Layouts are checked at 360 wide in German. A floating button never covers the last row or an empty state's button, and a sheet has no action below the fold.

## Accessibility & Inclusion

WCAG AA minimum in light and dark, for every accent: text 4.5:1, controls 3:1 (`test/theme/theme_contrast_test.dart`). Reduced motion (DisableAnimations) is respected by page transitions, sheets, dialogs, list entrances and the shared widgets; `MitlistAnimations.resolve` is the rule for anything new. All interactive elements should be keyboard-reachable and screen-reader labeled. Touch targets minimum 44×44pt.
