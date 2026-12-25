# What the server says without being asked twice

`lists_v1.json` is written from a running server by `TestLiveContract`
(`backend/cmd/api/live_lists_test.go`; `UPDATE_LIVE_CONTRACT=1` rewrites it) and
read by the app's `test/contracts/live_lists_contract_test.dart`. Ids, times and
tags in it are made up.

## Live events with contents

A `list:*` event may carry `contents`: what it is about, as it is while the
event is sent.

- `items`: lines as `GET /lists/{id}/items` gives them.
- `gone`: lines no longer there, `{id, updated_at}`. Without a time nothing is
  left of the line.
- `lists`: lists as `GET /lists` gives them; one with `archived_at` is put away.

`{}` means there is nothing to ask: a later event of the same burst brings it, or
the event says it all (`list:deleted`). No `contents` at all: ask. Connections
(integrations, widgets) never get any, and the event log keeps none: a replay is
described as things are then.

A line's `updated_at` rises with every change to its words, amount, price, note
or tick, so the later of two copies wins whichever way they came. A new order, a
charge or a link leaves it; `tag` stands for the whole row and changes with
those, too.

An app sends `X-Mitlist-Client-Id` with the stream. An event only it would hear
comes without contents, as it shows its own change already.

## GET /lists/sync?group_id=&held=

Every list that is not archived (200 at most), each with `items` unless the app
holds them as they are. `held`: for each list the app has whole, the sum of its
lines' tags modulo 2^52, in base 36, comma separated. `later: true`: too much for
this answer, read that list alone. An older server reads "sync" as a list's id and
answers 400 or 404.

## POST /reads

`{"reads": [{"path": "/lists?group_id=…", "etag": "…"}]}`, 40 at most, answers
`{"answers": [{"status", "etag", "retry_after", "body"}]}` in their order. Each is
the `GET` it would be alone, with the same rights and the same count against the
rate limit; 304 without a body when the `etag` still holds. Not for connections.
An older server answers 404 or 405.
