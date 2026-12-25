# The app

Flutter for Android, iPhone and the web, from one codebase. Riverpod for state, go_router for routes, Drift (SQLite) for the copy on the device.

## Run it

```bash
docker compose --profile dev up      # in the repository root: the database and the server
flutter pub get
flutter run
```

A debug build talks to `localhost:8000`. Everything else you can set is in [build settings](../docs/build-configuration.md).

## Check it

```bash
dart analyze lib/
flutter test test/<the files you touched>
```

On Linux the tests need SQLite: `sudo apt install libsqlite3-dev`. After changing a Drift table, run `dart run build_runner build`; the generated files are committed. After changing the icon, run `node scripts/brand-icons.mjs` in `landing/`, then `dart run flutter_launcher_icons` here.

## Where things are

| Folder in `lib/` | |
| --- | --- |
| `screens/`, `sheets/` | one folder per feature, and the bottom sheets |
| `widgets/`, `theme/` | the design system: use its components and tokens, not raw Material |
| `moments/` | motion and haptics |
| `repositories/`, `storage/` | the local database and what waits to be sent |
| `services/` | the API, the scanner, the words, notifications |
| `providers/`, `models/` | Riverpod providers and data classes |
| `l10n/` | five languages |

[AGENTS.md](../AGENTS.md) has the rules behind them: how changes survive a lost connection, how the design system works, and what to avoid.
