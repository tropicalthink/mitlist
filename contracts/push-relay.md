# Push relay: what the app receives

A self-hosted server with `PUSH_RELAY_URL` sends phone pushes through the
project's push relay (`backend/internal/pushrelay`, plans/056 2c). This is the
part of the protocol the app sees.

## Registering

The app registers its push token as today (`POST /auth/device-tokens`) and
may add `relay_key`: 32 random bytes, standard base64, generated once per
install and kept in secure storage. It goes to the app's own server only,
never to the relay. Registering without `relay_key` clears a stored key.

A server older than migration 000103 refuses the unknown field with 400:
register again without it.

## Notifications (FCM data, `type` = `relay`)

| Key | Value |
|---|---|
| `type` | `relay` |
| `c` | Present when the device registered a key. Standard base64 of `nonce (12 bytes) \|\| AES-256-GCM ciphertext \|\| tag (16 bytes)`, key = the device's `relay_key`, no additional data. The plaintext is the exact notification JSON the server sends today (`title`, `body`, `data`), the same string a direct FCM push carries as `data.payload`. |

The visible notification is the relay's placeholder ("New activity in your
household", in the owner's app language). On iOS the alert has
`mutable-content: 1`, so a notification service extension can open `c` and
replace the title and body. If `c` is missing or does not open, the
placeholder stays.

## Widget refresh

Unchanged from contract C6 (`contracts/widgets/`): data `type` =
`widget_refresh`, silent. Through the relay it carries no `group_id`.
WidgetKit pushes (iOS 26) reach the widget push token as before.
