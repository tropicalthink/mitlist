# mitlist

![mitlist: the trick to living together](https://mitlist.me/social/en.png)

The trick to living together: lists, chores, money and meals for the people you live with, on your own server. This one image is the app and its server; it needs a PostgreSQL 16 database beside it.

**[mitlist.me](https://mitlist.me)** · [Guide](https://github.com/tropicalthink/mitlist/blob/new-main-fr/docs/SELF_HOSTING.md) · [Source](https://github.com/tropicalthink/mitlist)

## Install

On 64-bit Linux with Docker:

```sh
curl -fsSL https://mitlist.me/install.sh | sh
```

It asks how your household will open mitlist, starts it with its database and says which address to open. The first account is yours; after that only people you invite get in.

## Or with your own compose file

Take [compose.yaml](https://github.com/tropicalthink/mitlist/releases/latest/download/compose.yaml) and put a file named `.env` beside it:

```dotenv
MITLIST_URL=http://192.168.1.20:8080
MITLIST_IMAGE=tropicalthink/mitlist
```

Then `docker compose up -d`. `MITLIST_URL` is what people type in their browser. The server makes its own keys, backs up every night and before each update, and `docker compose exec mitlist mitlist doctor` says how it is doing.

## Tags

- `latest`: the newest release
- `1.2`: the newest 1.2 release
- `1.2.0`: exactly that one

For `linux/amd64` and `linux/arm64`. The same image is at `ghcr.io/tropicalthink/mitlist`.
