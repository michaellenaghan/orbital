# Orbital

A Mac-only wrapper for web apps. Take an existing web server (PocketBase, a Go
binary, a NiceGUI app, …), drop it in an `.app` bundle, and get a native Mac
app. The same server runs unmodified on the desktop and in the cloud — the
only contract is HTTP to localhost.

## Using Orbital

If you have a web server and want to hand it to yourself or someone you know
as a Mac app — something that opens from the Dock, has a window, and quits
cleanly, with no terminal required — Orbital wraps what you already have with
a plist and a shell script. You don't modify your server: it just needs to
accept its port and any directory paths as command-line arguments, respond on
a health path, and exit on SIGTERM. The only contract between your web app
and the server is HTTP to localhost, identical to a cloud deployment — no
JS-to-native bridge, no IPC. The window is WKWebView, Safari's engine, so your
web app has to work in Safari; anything that leans on a Chromium-only behavior
won't run here.

This isn't for distributing to strangers — non-standard quirks are fine as
long as the recipient knows who to call, and signing is ad-hoc rather than
notarized. For more, please see [this](docs/theory-user.md).

**Wrap your own app:**

An Orbital app is a directory: an `Info.plist` plus everything else — server
binary (symlinks are fine; they're resolved at copy time), static assets,
icon. Copy `examples/todo/` as a template, then:

```sh
orbital/make-app.sh <app-dir> <output.app>
```

This copies `Info.plist` → `Contents/Info.plist`, everything else →
`Contents/Resources/`, the `Orbital` and `OrbitalWatchdog` binaries →
`Contents/MacOS/`, then ad-hoc signs the result — sufficient for handing the
app to yourself or someone you know, not for public distribution.

The `Orbital*` Info.plist keys:

| Key | Required | Meaning |
|---|---|---|
| `OrbitalExecutable` | yes | Server binary, relative to `Contents/Resources` |
| `OrbitalExecutableArguments` | yes | Argv; `${PORT}`, `${APPLICATION_SUPPORT}`, `${APPLICATION_RESOURCES}` expanded |
| `OrbitalPort` | yes | Fixed, app-unique port — picking a collision-free one is your job |
| `OrbitalOpenPath` | no | Initial path loaded in the window (default `/`) |
| `OrbitalHealthPath` | no | Polled until 2xx before showing the app (default `/`) |
| `OrbitalHealthTimeout` | no | Seconds to wait for first 2xx (default 10) — raise it if the server is slow to start |
| `OrbitalShutdownTimeout` | no | Grace between SIGTERM/SIGKILL (default 5) |
| `OrbitalSeedFromApplicationResources` | no | Items copied `${APPLICATION_RESOURCES}` → `${APPLICATION_SUPPORT}` before launch (default none) |

A missing required key surfaces as an alert at launch — never a silent
guess. `OrbitalSeedFromApplicationResources` is the escape valve for state
the server needs to mutate (e.g. PocketBase's migrations dir) — the bundle
itself must stay read-only. The server must not rely on relative paths or
its own working directory either — it runs in a disposable, always-empty
directory, so every path it needs has to arrive via
`${APPLICATION_SUPPORT}`/`${APPLICATION_RESOURCES}` instead.

**Iterate faster:** while you're still tuning `Info.plist` or server
arguments, skip the release build and signing step:

```sh
orbital/make-dev-app.sh <app-dir>
```

This builds a debug bundle and launches it directly, under a fixed dev
bundle ID so its Application Support data doesn't mix with your packaged
app's.

**Add an icon:** set `CFBundleIconFile` to `AppIcon` and put an
`AppIcon.icns` in the app dir. To make one from a single 1024×1024 PNG (stock
macOS tools only, no Xcode):

```sh
orbital/make-icns.sh icon-1024.png my-app/AppIcon.icns
```

**Run:**

```sh
open build/Todo.app
```

The app shows a loading screen while the server starts, then opens the web
view in a window whose size and position are remembered between launches.
Closing the window quits the app. A second launch while one's already running
activates the existing instance instead of opening a new one; if a foreign
process holds the configured port, the app shows an error and quits.

**Troubleshoot:** server log at `~/Library/Logs/<App>/server.log` (keyed by
app name) — if the server crashes while the app is running, the app shows an
error pointing here and quits. Application Support directory at
`~/Library/Application Support/<bundle-id>/` (keyed by bundle ID, stable
across app renames). Changing `CFBundleIdentifier` after the fact silently
creates a *new* Application Support directory and abandons the old one —
there's no migration. If the server itself is slow to start, raise
`OrbitalHealthTimeout`; a slow first page load once the server's already
healthy isn't something that setting affects.

For more, please see [this](docs/use-user.md).

## Developing Orbital

Orbital is for personal-scale Mac tools where Electron's weight is
disproportionate but a bare command-line process isn't enough. Mac-only is an
explicit constraint, not an oversight — for a cross-platform or distributed
app, Electron is the right answer. The web server and web app run with zero
modification; the only contract is HTTP to localhost. Native Mac conveniences
come from the wrapper and stay invisible to the server.

The wrapper is ~1100 lines on a deliberately narrow, stable API surface —
AppKit not SwiftUI, `Process`, `NSMenu`, `NSWindow`, `WKWebView` — so it can
be revisited years later without framework churn. It's an SPM package, not an
Xcode project, producing two binaries: `Orbital` (the app) and
`OrbitalWatchdog` (orphan protection). Server-lifecycle logic worth testing
in isolation lives in a separate AppKit-free library target, `OrbitalCore`;
`AppDelegate` itself is the composition root, with no separate `Config` or
`AppComposer` type sitting in front of it.

A few decisions carry the design:

- **No JS↔native bridge.** The frontend-to-backend contract is HTTP to
  localhost, identical to a cloud deployment — no IPC, no preload scripts. The
  bridge's absence is the enforcement.
- **Fixed port, not ephemeral.** The web origin is `http://127.0.0.1:PORT`,
  and localStorage / IndexedDB / cookies are keyed by origin; an ephemeral
  port would change the origin every launch and wipe local state. Each app
  picks its own uncommon port.
- **Single instance via `NSRunningApplication`.** Before starting the server,
  Orbital checks macOS's own process registry for an existing instance; if
  found, it activates that one and quits — no IPC or lock files. The health
  URL is then used only for its real job: knowing when the server is ready.
- **Orphan protection via a stdin pipe.** Orbital never spawns the server
  directly; it spawns `OrbitalWatchdog` holding a pipe to the watchdog's
  stdin. The watchdog spawns the server and waits for EOF — which the OS
  delivers when Orbital exits for any reason, including a crash — then SIGTERMs
  the server, SIGKILL after the grace period. Orbital owns the shutdown policy;
  the watchdog executes it. No server modification required.
- **Read-only bundle.** Servers never write inside the signed bundle;
  resources a server mutates (e.g. PocketBase's migrations dir) are seeded into
  Application Support on launch.

The shell gives the app a single window (size and position remembered, closing
it quits the app; a spinner and status text cover it until the first page
finishes loading), standard menus (About, Edit, View with reload and zoom,
Window), native JS dialogs and a native file panel for `<input type="file">`,
downloads to `~/Downloads`, external-link and `target="_blank"` routing to the
default browser while same-origin stays in place, and server stdout/stderr to
`~/Library/Logs/<App>/server.log` — with an error dialog if the server exits
unexpectedly. Signing is ad-hoc.

Consciously out of scope: auto-update, notarization/distribution, native
notifications, menu-bar extras, multiple windows, printing, custom URL
schemes, file associations, any JS↔native bridge, and Windows/Linux.

For more, please see [this](docs/theory-developer.md).

**Build:**

```sh
swift build --package-path orbital
```

**Run (development):**

```sh
orbital/make-dev-app.sh examples/todo
```

Builds a debug bundle and execs it directly — there's no unbundled `swift
run` mode; every run mode is a real `.app` bundle. The script always stamps
the bundle identifier to `local.orbital.dev` and the name to `Orbital Dev`,
so dev data/logs stay isolated from any real packaged app's, whichever app
dir it's pointed at.

**Test:**

```sh
swift test --package-path orbital
```

**Package:**

```sh
orbital/make-app.sh examples/todo build/Todo.app && open build/Todo.app
```

`make-app.sh` does its own release build of the wrapper, so there's no
separate build step. A missing `Info.plist` exits immediately with `error:
$APPDIR/Info.plist not found` (exit 66), before any build runs.

**Maintain the demo:** `examples/todo/` is the working demo and the template
the user docs point to.
- **Frontend** — `pb_public/index.html`.
- **Schema** — `pb_migrations/*.js`. Includes a migration that creates a
  superuser with a random password on first run, so a fresh `pb_data` never
  hits PocketBase's first-run browser installer.
- **Server binary** — `pocketbase`: replace in place to bump the PocketBase
  version.
- **Wiring** — `Info.plist`: the `Orbital*` keys.
- **Icon** — regenerate the placeholder when it needs to change:
  ```sh
  swift examples/make-todo-icon.swift /tmp/icon.png
  orbital/make-icns.sh /tmp/icon.png examples/todo/AppIcon.icns
  ```

For more, please see [this](docs/use-developer.md).
