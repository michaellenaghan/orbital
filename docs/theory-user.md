# Theory: User

The understanding behind Orbital for a developer who wants to wrap a web server
as a Mac app.

---

## 1 — Who

A developer who works on a Mac and has a web server they want to ship as a
simple Mac app. Not assumed to be a Mac app developer — many Mac developers
today have never written a native app. They need enough macOS familiarity to
edit a plist, pick a port, follow paths like `~/Library/Application Support/`,
and run a shell script; they don't need AppKit knowledge or any Swift.

They are building for themselves or for someone they know personally — not
distributing to strangers. This conditions what the tool needs to be: a
non-standard menu structure or other quirks are acceptable as long as the
recipient knows who to call.

## 2 — Why

The user has a working web server and wants to hand it to themselves or someone
they know as a Mac app — something that opens from the Dock, has a window, and
quits cleanly, without requiring the recipient to touch a terminal. Building a
proper native Mac app is too much work; Electron is too heavy for something
small. Orbital lets them wrap what they already have with a plist and a shell
script.

They don't want to modify their server to make this work, and Orbital asks for
very little: the server must accept its port and any directory paths it needs —
a read-only resources directory for static assets, a writable Application
Support directory for persistent state, or both — as command-line arguments,
respond to some health path, and exit on SIGTERM. No custom build, no SDK, no
desktop-specific code. Currently configuration is passed only as command-line
arguments; environment variable support would relax the constraint further and
is worth considering.

One constraint the server must respect: it must never write inside the app
bundle. Orbital provides `${APPLICATION_SUPPORT}` for mutable state and seeds
any resources the server needs there before launch.

## 3 — What

To the user, Orbital is a recipe: provide an app directory containing an
`Info.plist` with `Orbital*` keys, a server binary, and any static assets; run
`orbital/make-app.sh`; get a signed Mac `.app` bundle back. Signing is ad-hoc,
not notarized — sufficient for handing the app to yourself or someone you
know personally (§1), not for public distribution.

The configuration surface is the `Orbital*` Info.plist keys. Three are required:
`OrbitalExecutable` (the server binary, relative to `Contents/Resources`),
`OrbitalExecutableArguments` (the server arguments) and `OrbitalPort` (a fixed,
app-unique port — the user's responsibility to pick something uncommon that
won't collide). The rest are optional: server arguments (with `${PORT}`,
`${APPLICATION_SUPPORT}`, `${APPLICATION_RESOURCES}` template variables
expanded at launch), health and open paths, timeouts, and items to seed from
`Contents/Resources` into Application Support on every launch — shipped files
are overwritten so updates propagate, but files the server has written
alongside them are left untouched. Seeding only adds or replaces files; it
never removes them. If a file is dropped from the bundle in an update, the old
copy remains in Application Support and the server will still see it.

The resulting app opens from the Dock; shows a loading screen while the server
starts; displays the web app in a single window with standard Mac menus, whose
size and position are remembered between launches; stores data in
`~/Library/Application Support/<bundle-id>/` and logs in
`~/Library/Logs/<App>/`; shuts the server down cleanly on quit. Closing the
window quits the app. If the server dies while the app is running, the app
shows an error pointing at the log and quits.

The web app requires no desktop-specific code: the only contract between
frontend and server is HTTP to localhost, identical to a cloud deployment. No
JS-to-native bridge, no IPC, no preload scripts. The window is WKWebView —
Safari's engine — so the web app has to work in Safari; anything that depends on
a Chromium-only behavior won't run here.

The port must be fixed, not ephemeral: the web origin is
`http://127.0.0.1:PORT`, and localStorage, IndexedDB, and cookies are all keyed
by origin — a changing port would wipe them on every launch. If a second copy
of the app is launched and another instance is already running, the existing
instance is activated and the second copy quits. If a foreign program holds the
port, the app shows an error and exits.

What the user is responsible for beyond the plist: picking a collision-free
port; any initialization the server requires on first run; anything in the web
app that would need native capabilities Orbital doesn't expose.

## 4 — How

The starting point is `examples/todo/` — copy it as a template. Edit the
`Info.plist` to declare the `Orbital*` keys for the new server: at minimum
`OrbitalExecutable`, `OrbitalExecutableArguments` and `OrbitalPort`. Place the
server binary in the directory (symlinks work and are resolved at copy time).
Add static assets, seed items, and an `AppIcon.icns` if needed.

Build with `orbital/make-app.sh <app-dir> <output.app>` from the repo root. The
script copies everything into `Contents/Resources/`, places the Orbital
binaries in `Contents/MacOS/`, and ad-hoc signs the result — signing is
required. No Xcode, no provisioning profile. For quicker iteration,
`orbital/make-dev-app.sh <app-dir>` builds a debug bundle and runs it
directly, using a separate dev bundle ID so dev data lands in a different
Application Support directory and doesn't mix with the bundled app's data.

Two configuration choices have lasting consequences. The port must be fixed and
uncommon — pick something unlikely to collide with other apps or system
services. The bundle ID determines the Application Support path; changing it
silently creates a new Application Support directory and abandons the old
one. Logs use the app name instead — macOS convention uses the bundle ID
for persistent data and the app name for logs.

When things go wrong, the server log is at `~/Library/Logs/<App>/server.log`,
and the Application Support directory is at `~/Library/Application
Support/<bundle-id>/`. Only the server log's path is shown in error dialogs
at launch; the Application Support directory is something to check by hand.
The loading screen stays up until the server answers healthy *and* the
opened page finishes its first load; `OrbitalHealthTimeout` only bounds the
first part — if the server itself is slow to start, raise it. A slow first
page load, once the server's already healthy, isn't controlled by any
Orbital setting.
