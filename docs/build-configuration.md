# Build settings of the app

Optional features are switched on when the app is built, with `--dart-define=NAME=value`. Leave one out and its feature is simply not there: no crash, no message. So when something is "not showing up" in a local build, look here first.

| Setting | Without it |
| --- | --- |
| `API_BASE_URL` | A debug build uses `localhost:8000` (`10.0.2.2:8000` on the Android emulator). A web build uses the address it is served from. A release build on a phone asks for a server |
| `REQTRACK_APP_KEY` | No feature board and no Send feedback |
| `REQTRACK_URL` | The studio's tracker, which is right |
| `TURNSTILE_SITE_KEY` | Web only: new guests are not checked for being a person |
| `APP_CHECK_ENABLED` | Phones only: the app does not prove it is genuine. Only `true` turns it on |
| `GLITCHTIP_DSN` | No crash reports |
| `ENVIRONMENT` | `production` in release builds, else `development`. Only labels crash reports |
| `MITLIST_PRODUCT_EVENTS` | No usage statistics. With `true`, still only from people who turn them on |
| `WEB_APP_URL` | Invite links use the address the server reports, which is right |
| `TERMS_URL`, `PRIVACY_URL` | The pages on mitlist.me |

`grep -rn fromEnvironment frontend/lib` finds them all.

## Against the real server

```bash
flutter run --dart-define=API_BASE_URL=https://api.mitlist.me
```

Leave `APP_CHECK_ENABLED` off: a debug build cannot pass that check.

## What the official builds set

- **Web** (`build-prod.yml`): `API_BASE_URL`, `GLITCHTIP_DSN`, `ENVIRONMENT`, `REQTRACK_APP_KEY`, `REQTRACK_URL`, `TURNSTILE_SITE_KEY`
- **Phone beta** (`mobile-beta.yml`): `API_BASE_URL`, `GLITCHTIP_DSN`, `ENVIRONMENT`, `APP_CHECK_ENABLED`. It leaves out `REQTRACK_APP_KEY`, so builds made there have no feature board.

The phone apps' Firebase settings come from `google-services.json` and `GoogleService-Info.plist`, not from here.

## Adding one

1. Read it in a small class in `lib/config/`, off by default, and show the feature only when it is set.
2. Work out the fallback in a getter, not in `defaultValue`: a secret that is unset in CI arrives as an empty value, which hides the default.
3. Add it to `Dockerfile.prod` and the workflows that need it, and to the table above.
