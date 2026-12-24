# mitlist for Home Assistant

Your household's shopping lists and chores as to-do lists, its week as a calendar, and sensors for what is due. Changes show up live in both directions.

## Install

In a terminal, in Home Assistant's `config` folder:

```sh
curl -fsSL https://github.com/tropicalthink/mitlist/archive/new-main-fr.tar.gz |
  tar xz --strip-components=2 mitlist-new-main-fr/home_assistant/custom_components
```

Or copy [`custom_components/mitlist`](custom_components/mitlist) there by hand. To update, do it again. HACS cannot install it yet.

Then:

1. Restart Home Assistant.
2. In mitlist, open **You → Connections → Integrations** and create a connection. Copy the token; it is shown once.
3. In Home Assistant, open **Settings → Devices & services**, add **mitlist**, and enter the token with your server's address: `https://api.mitlist.me`, or your own if you run it yourself.

The integration's options choose households, what to include and how often to check when live updates are not available (every five minutes).

## Automations

Besides the to-do lists, there are actions to skip or move a chore, put a recipe or the week's meals on a shopping list, add an expense and answer a payment. Find them under `mitlist.` in the action picker; with more than one account, set `entry_id`.

## When something is off

- **Nothing updates.** Look at the connection sensor. `auth_failed` means the token was revoked: create a new one in mitlist and sign in again from the integration. `disconnected` recovers by itself.
- **Still stuck.** Download the diagnostics from the integration's page and [open an issue](https://github.com/tropicalthink/mitlist/issues).

Removing the integration deletes nothing in mitlist.

## Work on it

```bash
pip install -r requirements_test.txt
ruff check custom_components tests
PYTEST_DISABLE_PLUGIN_AUTOLOAD=1 PYTHONPATH=. pytest -q tests
```
