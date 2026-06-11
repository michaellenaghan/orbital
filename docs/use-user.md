# Use: User

The use of Orbital for a developer who wants to wrap a web server as a Mac
app. Assumes `docs/theory-user.md` as context.

---

**Configure (write an Info.plist):**
An Orbital app dir needs an `Info.plist` declaring `Orbital*` keys, on top of
the standard macOS bundle keys (`CFBundleExecutable`, `CFBundleIdentifier`,
etc. — see `examples/todo/Info.plist` as a template).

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
guess. The server itself must accept port and paths as command-line
arguments, respond on a health path, exit on SIGTERM, and never write inside
the bundle — `OrbitalSeedFromApplicationResources` is the escape valve for
state the server needs to mutate (e.g. PocketBase's migrations dir). The
server must not rely on relative paths or its own current working
directory either — Orbital gives it a disposable, always-empty directory to
run in, precisely so nothing can be reached that way; every path the server
needs has to arrive via `${APPLICATION_SUPPORT}`/`${APPLICATION_RESOURCES}`
in `OrbitalExecutableArguments`.

**Add an icon:**
Set `CFBundleIconFile` to `AppIcon` in `Info.plist`, and put an
`AppIcon.icns` in the app dir. To make one from any single 1024×1024 PNG
(stock macOS tools only, no Xcode):
```sh
orbital/make-icns.sh icon-1024.png my-app/AppIcon.icns
```
Optional — no failure signal if skipped.

**Package:**
```sh
orbital/make-app.sh <app-dir> <output.app>
```
E.g.: `orbital/make-app.sh examples/todo build/Todo.app && open build/Todo.app`.

The script does its own release build of the wrapper, so there's no separate
"build Orbital first" step. Convention: `<app-dir>/Info.plist` becomes
`Contents/Info.plist`; everything else in `<app-dir>` copies into
`Contents/Resources` with symlinks resolved (so a server binary can be a
symlink into a shared location). A missing `Info.plist` exits immediately
with `error: $APPDIR/Info.plist not found` (exit 66), before any build runs.
The result is ad-hoc code-signed — sufficient for handing the app to
yourself or someone you know, not for public distribution.

**Iterate:**
While tuning your `Info.plist` or server arguments —
```sh
orbital/make-dev-app.sh <app-dir>
```
Builds a debug bundle and launches it directly: no release build, no
separate signing step. Uses a fixed dev bundle ID, so its Application
Support data never mixes with your packaged app's.

**Run:**
```sh
open build/Todo.app
```
The app shows a loading screen while the server starts (reflecting
`OrbitalHealthPath` being polled), then opens the web view. Launching a
second copy while one is already running activates the existing instance
instead of opening a new one; if a foreign process holds the configured
port, the app shows an error and quits instead.

**Troubleshoot:**
- Server log: `~/Library/Logs/<App>/server.log` (keyed by app name). If the
  server crashes while the app is running, the app shows an error pointing
  here and quits.
- Application Support directory: `~/Library/Application Support/<bundle-id>/`
  (keyed by bundle ID — stable across app renames).

Changing `CFBundleIdentifier` after the fact silently creates a *new*
Application Support directory and abandons the old one — there's no
migration. If the server itself is slow to start, raise
`OrbitalHealthTimeout` in the `Info.plist`; a slow first page load once the
server's already healthy isn't something that setting affects.
