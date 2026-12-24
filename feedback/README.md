# The feedback board

[feedback.mitlist.me](https://feedback.mitlist.me): ideas and bug reports, votes, a thread per post, a roadmap and what shipped. It is the same board as in the app.

[Astro](https://astro.build) on a Cloudflare Worker. It stores nothing itself: posts, votes and comments live in the studio's request tracker, reached through the `REQTRACK` service binding, so the browser never talks to it.

```bash
npm install
cp .dev.vars.example .dev.vars   # then paste mitlist's intake key
npm run dev                      # localhost:4321, talks to the real tracker
npm run check
npm run deploy
```

`REQTRACK_APP_KEY` is the key the app is built with; set it once with `npx wrangler secret put REQTRACK_APP_KEY`.

## Good to know

- **Signing in.** Reading is open. Voting and posting need a mitlist account, by password, Google or Apple. The session is an HttpOnly cookie on this address, renewed and checked in `src/middleware.ts`. Google and Apple need `https://feedback.mitlist.me/auth/callback` in the server's `OAUTH_REDIRECT_ALLOWLIST`.
- **One vote per person.** The mitlist user id is sent as `voterRef`, as the app does, so a vote can be taken back from either. The tracker keeps only a hash.
- **Limits.** The tracker allows 30 calls a minute per visitor. Anonymous reads are cached for 30 seconds; a signed-in person's are not.
- **What shows here** is decided in Staffroom: a public request appears, its status picks the roadmap column, public replies show as "mitlist team", and the target release groups it under Updates.
