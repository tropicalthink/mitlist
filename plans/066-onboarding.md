# 066: Getting started, end to end

Branch `feat/066-onboarding` from `a2f1d41eb`. Owner: the paths into the app (store or web link, sign-up, invite, household setup) and the first visit to each tab. The tabs' daily use belongs to feat/064-*. Yardstick: D-50 (calm, delightful, smart, connected), D-20 calm direction, the prompt budget.

Labels: **measured** (the walk harness or a test), **code** (read in the source), **inferred** (judgment).

## Scoreboard (kept current)

| # | Change | Status | Commit |
|---|---|---|---|
| 1 | Invitee joins from the invite page with just a name (guest door when the server allows guests) | done | `c2aae26a4` |
| 2 | An invitee who signed up for the invite is not asked to accept it again | done | `a2b4f14f2` |
| 3 | "Continue with email" opens the sign-up form, not a second chooser | done | `8c564a937` |
| 4 | The code step is titled "Verify your email" (not "Create your account") and verifies itself once 8 characters are in | done | `8c564a937` |
| 5 | Currency is guessed from the device's region, not the app language | done | `4cf2b7396` |
| 6 | Household setup on one screen: the name comes suggested; a code is the quiet alternative | done | `4cf2b7396` |
| 7 | "Get started" goes to the account step; the sample tour becomes an optional "See how it works" | done | `8c564a937` |
| 8 | D-53: "What will you use mitlist for?" leaves the first run for a quiet last step on Home's quick start (settled with feat/067, which owns Home) | done | see git log |
| 9 | A first shopping list in one tap, from the Lists tab and the quick start; its name and type are the button's words (D-51) | done | see git log |
| 10 | Account step: email is a third door beside Google and Apple; the guest start is a quiet "Just looking?" line | done | see git log |
| 11 | After-walk screenshots in German at 360 wide and in dark mode | done | outside the repo |

## How it was measured

A widget-test walk harness (scratchpad only, never committed: `/tmp/claude-1000/s/338431829971/scratchpad/ux-066-onboarding/harness/walk_test.dart`) mounts the real screens (welcome, tour, sign-up, onboarding, join landing, Home in the real bottom-nav shell, the tabs) behind the app's own redirect rules (`resolveAppRedirect`), with fake services, at 390x844. It taps through each path the way a person would and records, per screen, the words visible in the viewport, text fields, buttons, taps so far and characters typed, and renders a PNG. Rendered on ada with `mb-run flutter`.

Time model (inferred, stated so the numbers can be checked): a person skims 4 words a second, a tap with its decision takes 1.5 s, typing runs 3.5 characters a second, and fetching an emailed code takes 45 s (switch to the mail app, wait, copy, come back).

## Baseline (measured, en, 390 wide)

| Path | Screens before Home | Words read | Fields | Taps | Characters typed | Email round trip | Estimated time to Home |
|---|---|---|---|---|---|---|---|
| Creator, email | 11 (welcome, tour x3, sign-up chooser, sign-up form, code, choose, name, invite, areas) | 487 | 7 | 17 | 63 | yes | about 3.5 min |
| Invitee from a link, email | 6 (invite welcome, sign-up chooser, sign-up form, code, accept invite, you're in) | 162 | 4 | 10 | 56 | yes | about 2 min |

Per screen (words / fields / buttons): creator: welcome 44/0/2, tour 1 54/1/3, tour 2 57/0/2, tour 3 102/0/4, sign-up chooser 33/0/4, sign-up form 41/3/4, code 42/1/3, choose 37/1/3, name 19/1/3, invite 22/0/3, areas 36/0/2, Home 23/0/1. Invitee: invite welcome 21/0/2, chooser 33/0/4, form 41/3/4, code 42/1/3, accept 15/0/2, you're in 10/0/1, Home 38/0/2.

Screenshots: `/tmp/claude-1000/s/338431829971/scratchpad/ux-066-onboarding/before/en390/`.

## Competitive teardown

Researched on the web 2026-12-11 (store reviews, help centres, review sites; Reddit search returned nothing usable). Patterns are described in our words; no competitor's name, look or wording is copied into the app.

| Job at the start | Best pattern seen | mitlist today | Gap |
|---|---|---|---|
| An invitee who never asked for an app | Open the link, pick or type your name, you're in; an account can come later (bill-splitting apps); a single list usable from a link with no account (a grocery app) | Invite page offers only "Create account to join" or "Sign in": name, email, password, an emailed 8-character code, then Accept invite again (measured: 6 screens, 56 characters, a mail round trip) | The largest gap. Guests already exist server-side; the invite page does not offer them |
| Get the others in | Invite link right after setup, skippable; code as a fallback | Invite beat after naming, Share/Copy/QR, "Later" | At par |
| First shared list | A ready list opens right after sign-up with autocomplete | Home's quick start opens "Create a list"; Lists' empty state has one-tap Groceries / Household supplies / To do | Close; the list sheet is one more stop |
| First split bill | "+", names, share | Money's empty state | Owned by feat/064-money |
| First chore rota | Rooms and preset chores with intervals, delete what does not fit | Chore starter (feat/064-chores) | Owned by feat/064-chores |
| Second device | Same email, everything returns | Sign-in; data comes from the server and the local cache | At par (guests must add an email first, and the You screen says so) |
| Members without a phone | Profiles without a device | None | Out of scope here (new feature area, a call) |

Top complaints in the category: the link drops people at a generic sign-up instead of the household; an existing account blocks joining; the invited email must match exactly; an account is needed before any value; relatives never sign up; a shared family login; sharing behind a paywall; you cannot assign anything until someone has joined.

What people love: changes from the others show up at once; sharing is free; easy to hand to a reluctant partner; joining by link with no login; reaching people without the app; defaults instead of a blank page.

Activation evidence: in a 70-person test, tutorial viewers were no more successful (91% vs 94%) and rated tasks harder (NN/g, mobile tutorials); the first week predicts three-month retention (Amplitude, 2,600 products); Google sign-in is about 15x faster than a magic link and an emailed code beats a link (sign-in data from an auth vendor). No rigorous public number exists for email-verification drop-off; vendor figures (20 to 50%) are directional only.

mitlist's unfair advantages here: one household system (a list tick, a receipt, a chore and the calendar feed each other), on-device grocery intelligence from the first item, guests that exist already, invite links with a public preview, offline-first, self-hostable with invite-only sign-up.

## The people, walking it

Each row: what they see, feel, wonder, and where they give up. "First value" means the moment the app has done something for them.

| Person | Path | Sees and feels | Gives up at |
|---|---|---|---|
| Couple moving in together (one sets up) | Creator | Three sample pages before an account, then the account, the code, a choice between a code and creating, a name, an invite, a question | The tour (they came to set up, not to read), or the mail round trip |
| Family, one parent sets up | Creator, then invites the other parent and teens | Same as above; the teens get an invite link that asks for email + password + code | Teens at the invite sign-up |
| Flatshare of four strangers splitting bills | Invitees by link | "Sam invited you to Flat 3B · 4 people", then a full account form for an app they did not choose | The form, measured at 3 fields + mail round trip |
| Invited by a link, never asked for an app | Invitee | Same | Same; the single biggest drop (inferred, matches the category's top complaint) |
| Only wants a shared shopping list today | Creator | Areas question lets them pick lists only (good); Home then offers "Create a list" | Nowhere fatal, but 11 screens before the list |
| Came for splitting bills | Creator | Tour page 2 shows a split (good), then the same funnel | As above |
| Older person, not good with phones | Either | Many screens, small "Change" and "Paste" ghost buttons, an 8-character code typed by hand | The code step and the second chooser ("Continue with email" then "Sign up with email") |
| Screen reader user | Either | Labels are present on the main controls (code); the code step's heading still reads "Create your account" after the account was made | The repeated chooser costs a full re-read |
| German speaker on a 360 dp phone | Either | Tour page 3 and the sign-up form scroll; long German button labels fit (measured in 059/061) | n/a |
| Privacy-minded self-hoster | Creator on own server | Server picker on login, invite-only and closed sign-up explained on the sign-up screen; email optional when the server has none | n/a |
| Someone in a second household | Signed in, new invite | Join landing asks to accept; Home switches | n/a |

Perspectives:
- Product designer (calm, one next step): every screen has one solid button except "choose", where the solid one is a disabled Join for a creator who has no code. The code step keeps "Create your account" as its title after the account exists.
- Growth (activation): no product event exists for "first item added"; the funnel has welcome_shown, signup_completed, household_created/joined, intent_answered (code: `services/product_events.dart`). Time to first value is dominated by the 11 screens before Home and the mail round trip.
- Accessibility auditor: AppButton is a real button (059). The choose screen's "Create a household" is a Semantics button. The code field has no autofill hint for one-time codes (code).
- Copywriter: 487 words before Home in English; the tour's three headlines carry most of them.
- Skeptic: "Why do I need an account, a password and an emailed code to tick off milk that my flatmate added?"

## Problems, ranked by how many people hit them and how badly

1. Every invitee must make a full account (name, email, password, mail round trip) and then accept the invite a second time. Hits every household member but the first. (measured)
2. The creator reads three sample pages before the account step. Hits every creator. (measured: 213 of 487 words)
3. "Continue with email" leads to a second chooser that asks again. Hits every email creator who took the tour. (measured)
4. The currency guess uses the app's language without its region, so every English speaker outside the US gets USD, and Swiss German speakers EUR. (code: `Localizations.localeOf` resolves to a supported locale with no country)
5. Choose then name: two screens to create, with a disabled solid Join leading for a creator who has no code. (measured)
6. The code step keeps the sign-up title and needs an extra tap once the code is in. (measured)

## Design (phase 2)

Principles that shaped it: Subtract Before You Add (fewer screens before any addition), Experience First, Prove It Works (the harness reruns every path), Test Behavior Not Implementation (every behaviour gets a failing widget test first), Fix Root Causes (currency).

- **Invitee:** the invite page leads with "Join Flat 3B": one field, "Your name", and a solid Join. That makes a guest account (`POST /auth/guest?invite_code=`, which an invite-only server already accepts with a household invite), sets the name (`PATCH /users/me`), and joins. Google and Apple stay one tap below; "I have an account" stays. A server without guests keeps today's buttons. The person can add an email later from You, as every guest can. Calm: one field, one solid button. Connected: the household's name and inviter are the headline.
- **No second yes:** someone who signed up or signed in from an invite lands on "You're in" straight away; a signed-in person opening a new link still sees Accept / Decline.
- **Creator:** "Get started" opens the account step (Google, Apple, email form, guest); the sample tour stays one tap away as "See how it works" on the welcome page. The code step is titled "Verify your email" and verifies itself on the eighth character.
- **Household setup on one screen:** "Name your household" with "{name}'s home" filled in and selected, the currency from the device's region, and Create. "Have an invite code?" is a quiet line that opens the code field in place.
- Nothing here adds a prompt; the invite beat and the areas question stay (removing either is the user's call).

## Targets (before -> target -> after)

After: measured by the walk harness on `4cf2b7396` (en, 390 wide, light and dark), except where marked **code**. Words are the words visible on the screens before Home.

| Path | Screens before Home | Taps | Characters typed | Words read | Mail round trip |
|---|---|---|---|---|---|
| Invitee, name door | 6 -> 2 -> **2** | 10 -> 3 -> **3** | 56 -> about 3 -> **3** | 162 -> **51** | yes -> **no** |
| Invitee, email | 6 -> 5 -> 5 (code) | 10 -> 9 -> 8 (code: no Accept, no Verify tap) | 56 -> 56 -> 56 | | yes |
| Creator, email | 11 -> 7 -> **6** | 17 -> 12 -> **9** | 63 -> 55 or fewer -> **56** | 487 -> **240** (de 360: 237) | yes |
| Creator, guest (new on the account step) | 9 before (code: welcome, 3 tour pages, guest, choose, name, invite, areas) -> **4** | **5** | **7** | **141** | no |

All targets met. Second pass (D-53): the areas question left the first run, so the creator paths lose a screen. Walked in en at 390 and de at 360, light and dark; German reads within 3 words of English on every path. Screenshots: `/tmp/claude-1000/s/338431829971/scratchpad/ux-066-onboarding/before/` and `.../after/shots/{after_en390,after_en390_dark,after_de360,after_de360_dark}/` (outside the repo).

## D-50 score per path (before / after; 1 poor to 5 good, inferred)

| Path | Calm | Delightful | Smart | Connected |
|---|---|---|---|---|
| Creator, email | 2 / 4 | 3 / 3 | 2 / 4 | 2 / 2 |
| Invitee | 2 / 5 | 3 / 4 | 2 / 4 | 3 / 4 |
| First visit to a tab | 4 / 4 | 3 / 3 | 3 / 3 | 3 / 3 |

Why the after scores: calm, the creator reads 272 words instead of 487 and meets one solid button per screen; the invitee reads 51. Smart, the household name and currency arrive filled in, and the code verifies itself. Delightful, the invitee is in their household in about ten seconds. Connected, the invitee lands in a household that already has people and lists; the creator's first minutes still show one area at a time (the tabs' first visits belong to feat/064-*). The first tab visit is unchanged in 066.

## Decided (D-53, 2026-12-11)

All four calls as recommended: name-only join kept; the tour stays behind "See how it works"; email verification stays blocking; "What will you use mitlist for?" moved into Home's quick start (built, item 8).

## Calls for the user (answered, kept for the record)

1. **Guest door on invites** (built, reversible). It reverses 048's "no guest door on the invite page": an invitee joins with a name only, and the server's existing guest account carries the invite. Recommendation: keep it. It is the one change that halves the joiner's path, and invite-only and closed servers keep the account doors (tested).
2. **The sample tour** (kept, now optional behind "See how it works"). Recommendation: delete it in a later release if product events show almost nobody opens it; tutorials before use rarely help.
3. **The invite beat and the "what will you use" question** after creating a household (kept). Recommendation: keep the invite beat (it is how a household becomes connected); fold the areas question into Home's quick start, which would save one screen and 36 words.
4. **Email verification stays blocking** (048 decision 8 stands). Recommendation: keep; the guest start now covers people who want to try first.
