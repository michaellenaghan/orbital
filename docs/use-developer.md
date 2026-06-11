# Use: Developer

The use of Orbital for a developer reading or modifying the wrapper itself.
Assumes `docs/theory-developer.md` as context.

---

**Build:**
```sh
swift build --package-path orbital
```
Release build (what `make-app.sh` does internally):
```sh
swift build -c release --package-path orbital
```

**Run (development):**
```sh
orbital/make-dev-app.sh examples/todo
```
Builds a debug bundle and execs it directly — there's no unbundled `swift
run` mode; every run mode is a real `.app` bundle (theory §4). The script
always stamps the bundle identifier to `local.orbital.dev` and the name to
`Orbital Dev`, regardless of what `<app-dir>/Info.plist` says, so dev
data/logs stay isolated from any real packaged app's. Unlike the old `swift
run` path, this can be pointed at any app dir, not just `examples/todo`.

**Test:**
```sh
swift test --package-path orbital
```
`swift test` builds the whole package, not just the test target's declared
dependencies — that's why `WatchdogTests` and `ServerWatchdogTests` can find
`OrbitalWatchdog` sitting next to the test bundle (each looks in the parent
of its own bundle path) without any explicit dependency wiring. If the build
is ever scoped down, that lookup would start failing silently rather than
with an obvious "build OrbitalWatchdog" message.

**Maintain the demo:**
`examples/todo/` is the working demo and the template the user docs point to.
Pieces:
- **Frontend** — `pb_public/index.html`.
- **Schema** — `pb_migrations/*.js`. Includes a migration that creates a
  superuser with a random, never-surfaced password on first run, so a fresh
  `pb_data` never hits PocketBase's first-run browser installer — the admin
  UI isn't part of this app's flow anyway (`OrbitalOpenPath` is `/`).
- **Server binary** — `pocketbase`: replace in place to bump the PocketBase
  version.
- **Wiring** — `Info.plist`: the `Orbital*` keys; edit when Orbital's config
  surface changes or the demo's PocketBase invocation changes.
- **Icon** — regenerate the placeholder when it needs to change:
  ```sh
  swift examples/make-todo-icon.swift /tmp/icon.png
  orbital/make-icns.sh /tmp/icon.png examples/todo/AppIcon.icns
  ```
  The `.swift` source must stay in `examples/`, not `examples/todo/` —
  `make-app.sh` copies everything in the app dir except `Info.plist` into the
  bundle, so a script living inside `todo/` would ship inside `Todo.app`.

After any change here, verify end-to-end:
```sh
orbital/make-app.sh examples/todo build/Todo.app && open build/Todo.app
```
