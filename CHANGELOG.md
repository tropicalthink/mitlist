# Changelog

What changed for the people who use mitlist, and for those who run it.

## [1.2.0] - 2026-12-24

The first release you can run yourself with one command.

### Run it yourself

- `curl -fsSL https://mitlist.me/install.sh | sh` asks one question and ends with an address.
- One image holds the app and its server, on [GitHub](https://github.com/tropicalthink/mitlist/pkgs/container/mitlist) and [Docker Hub](https://hub.docker.com/r/tropicalthink/mitlist), for Intel/AMD and ARM.
- `./mitlist doctor` says what is wrong and how to fix it. `./mitlist update` backs up first and goes back if the new version fails.
- The phone app connects by scanning a code, and can get notifications through a relay that never sees what they say.

### Start

- The app opens on a shopping list. No account needed; you can save it to one later.
- An invite opens in the browser: type a name and you are in. Or say its four-character code out loud.

### Lists

- A new scanner reads handwritten lists on phones and in browsers, on the device. You check its reading beside the photo. [How it reads](docs/how-it-reads.md)
- The add line suggests as you type, in five languages, and learns your household's words. Paste a whole list and it becomes lines.
- Undo and redo. Tap a line to edit it in place.
- While someone else has the app open, you see each other's changes within a second or two.

### Money

- Split a receipt item by item.
- See what was spent this month, by category.
- mitlist offers to repeat a bill you keep adding, and a repeating bill follows who lives there.

### Chores

- Say when you are away, and your turns pass on.
- Give a chore more or less weight, so the split is fair.

### Meals

- Recipe links work from many more sites, and from TikTok and YouTube.
- Plan leftovers and eating out. Cooking timers ring with the phone locked.
- mitlist remembers what you cooked and suggests from it.

### Household

- Nobody is the admin. Who moved in first decides the few things that need deciding.
- Set someone's last day, and they are reminded to settle up.
- Came back with a new account? "That was me" gives you your old place back.
- Share your own calendar as busy times or with titles, per household.
- Households of twelve or more can have sections, such as floors.
- The feed shows everything that happened, page by page.

### Everywhere

- In a browser the app opens without a connection after the first visit.
- Works with a keyboard and a screen reader, and with large text.

## 1.0.1 to 1.0.5 - September and October 2026

- Home screen widgets, list reminders, text size and bold text settings, and a filter for chore zones.

[1.2.0]: https://github.com/tropicalthink/mitlist/releases/tag/v1.2.0
