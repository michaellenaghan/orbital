# Theory: Developer

The understanding behind Orbital for a developer reading or modifying the
wrapper itself.

---

## 1 — Who

A developer reading or modifying the Orbital wrapper itself. Baseline: AppKit
and Swift; macOS bundle mechanics; aware of Electron and its costs. Not assumed
to know PocketBase or any particular server — the demo is just a demo.

## 2 — Why

Orbital is for small personal tools backed by web servers, where Electron's
weight — bundle size, resource use, dependency surface, complexity — is
disproportionate, but a bare command-line process isn't right either. For a
serious distributed app, or one that needs to run cross-platform, Electron is
the right answer. The target here is personal-scale Mac tools small enough that
Electron feels like overkill.

Mac-only is an explicit constraint. Cross-platform GUI development is out of
scope — the developer doesn't develop GUI apps for other platforms. Taking on
that responsibility would be the wrong trade; Electron already handles it.

The web server and web app should run as a Mac app with zero modification — the
only contract is HTTP to localhost, identical to cloud deployment. Native Mac
conveniences (dialogs, downloads, menus, window chrome) come from the wrapper,
invisible to the server and web app. Desktop-specific code in the web app is
undesirable, but not an absolute rule; a future initialization hook or some
other narrow native integration could be justified by a concrete need, but it
hasn't been yet.

The wrapper itself stays small and low-maintenance: native WebKit (WKWebView)
rather than a bundled browser, ~1100 lines, built on stable APIs — AppKit not
SwiftUI, `Process`, `NSMenu`, `WKWebView` — so the code can be revisited months
or years later without framework churn.

## 3 — What

Orbital is a reusable Mac application shell: an AppKit/Swift binary that wraps
any HTTP server as a standard Mac `.app` bundle. The packager contributes an
Info.plist (declaring `Orbital*` keys), a server binary, and any static assets;
`make-app.sh` assembles these into a signed bundle. The packager writes no Swift
and doesn't have to open Xcode.

The shell provides: a single WKWebView window pointed at the server's localhost
port — its size and position remembered across launches, and closing it quits
the app (there is no second window to reopen); standard Mac menus (About, File,
Edit, View, Window); ad-hoc code signing for local use; server lifecycle
management (start, health-check, graceful stop). A companion binary,
OrbitalWatchdog, ensures the server is reaped even on app crash. The app bundle
stays read-only; resources the server needs to mutate are copied into
Application Support before launch.

Configuration is entirely through Info.plist: three required keys
(`OrbitalExecutable`, `OrbitalExecutableArguments`, `OrbitalPort`), the rest
optional with defaults. Missing required keys surface as an alert at launch;
the app never guesses.

The port must be fixed, not ephemeral: web storage (localStorage, IndexedDB,
cookies) is keyed by browser origin, and the port is part of the origin. An
ephemeral port changes the origin every launch and silently wipes local state.
Each wrapped app claims its own uncommon, collision-free port.

Consciously excluded: auto-update, notarization and distribution tooling,
native notifications, menu-bar extras, multiple windows, printing, custom URL
schemes, file associations, any JS-to-native bridge.

## 4 — How

The app is an SPM package producing two binaries: `Orbital` (the app) and
`OrbitalWatchdog` (the orphan-protection helper). `make-app.sh` assembles both
into a standard `.app` bundle alongside the packager's server and assets. There
is no Xcode project. The implementation deliberately targets a narrow, stable
API surface — `NSApplication`, `NSMenu`, `NSWindow`, `WKWebView`, `Process` —
which has been stable for many years and is expected to remain so.

`OrbitalCore` holds the logic that doesn't depend on AppKit and is worth
testing in isolation: `seed` (the merge-copy that seeds Application Support),
`ServerWatchdog` (spawns and tracks the watchdog subprocess, and owns the
server log), `Origin` (the web view's permanent same-origin/URL facts),
`Client` (the launch-time port-and-readiness probes), and `isPortFree` (the
launch-time port-conflict probe). Each earns its place by hiding real
mechanism — merge-copy semantics, watchdog/pipe/SIGKILL timing, same-origin
comparison nuance (127.0.0.1 and localhost are different origins even though
they reach the same server, and scheme is checked too — https:// to the same
host:port doesn't match), a deadline-driven retry loop, and raw socket code —
not by being a bag of facts. `seed` is a plain function, not a type: it's
constructed and used exactly once at its one call site (`AppDelegate`), so
there's no lifetime or invocation-order complexity for a type to hide —
unlike `ServerWatchdog`, which spans the app's whole run and genuinely needs
to be one. `ServerWatchdog` was originally named `ServerProcess`, which kept
inviting the wrong mental model — it manages the *watchdog* process, never the
server directly, and the server's exit status only reaches it because
OrbitalWatchdog re-exits with the server's own status once the server dies.
Seeding itself copies resources the server needs to mutate from
`Contents/Resources` into Application Support before launch via a merge-copy
that overwrites shipped files while leaving server-added files untouched.

`AppDelegate`, in `Orbital`, is the real and only composition root: it reads
and validates its own bundled Info.plist directly, builds every collaborator,
and sequences launch and shutdown. There is no separate `Config` or
`AppComposer` type. Earlier versions of the wrapper had both, but each was a
boundary around data or straight-line construction with exactly one caller —
which meant they hid nothing from that caller — so they were deleted and
their content absorbed into `AppDelegate`, either inline or as a handful of
private methods.

The test that shaped this: *if a boundary collapsed into its one caller,
would the caller need to know anything it doesn't already need to know?* A
boundary passes if it hides a mechanism — an invariant, a fiddly protocol, a
retry loop — the caller would otherwise have to get right itself. A second,
independent pass condition: does keeping the content inline blur the calling
function's level of abstraction (60 lines of straight-line `NSMenu`
construction sitting inside the launch sequence, for instance)? Either reason
justifies a private method or a separate type; neither means every
extraction is free — a helper method costs a reader a jump, a read, and a
return, so it has to earn that cost rather than being added reflexively.
`App` is the one new type this produced: it exists to hide `bundleID`, which
has no legitimate use anywhere except two questions ("is another instance
already running," "where does Application Support go") — rather than thread
the raw bundle identifier to whoever needs to ask, `App` answers the
questions directly. It reads `Bundle.main` itself — `init() throws` is the
only way to construct one — rather than having `AppDelegate` read the bundle
piecemeal and pass the pieces in.

`App` also holds the declared `Orbital*` launch configuration (server
executable and arguments — raw and with `${PORT}`/`${APPLICATION_SUPPORT}`/
`${APPLICATION_RESOURCES}` already expanded — port, paths, timeouts, seed
items), read and validated in the same `init()`. This looks at first like
the old `Config`'s job, but it isn't the same mistake: what made `Config`
bad wasn't "more than one kind of value in one type," it was a two-branch
`load()` (bundled vs. unbundled) tangled with parsing, and a passive data
bag picked apart by two different composition-adjacent types
(`AppComposer` and `AppDelegate`). Neither applies here — the self-location
branch is gone entirely now that every run mode is a real bundle, `App` has
real behavior (`alreadyRunningInstance()`), and there is exactly one
consumer for every property on it, old and new alike: `AppDelegate`. Since
there's no actual split by consumer to preserve, merging the declared
configuration in removes a second, redundant `do`/`catch` block from
`AppDelegate` rather than adding ceremony.

Every property besides `bundleID` stays plain and exposed, since each is
also a legitimate value in its own right (window title and alert text;
inputs to the server process; the source for seeding). `logFile` folds in
the one specific file every caller actually wants, keyed by app name
(human-readable), against `supportDirectory` keyed by bundle ID (stable
across app renames). `name`, like `bundleID` and `resourcesDirectory`, is a
hard requirement checked in the same guard as the rest — every real
Info.plist sets `CFBundleName`, so a silent fallback would be exactly the
kind of guessing the rest of the project deliberately avoids.

Orbital never spawns the server directly. It spawns `OrbitalWatchdog`, holding
the write end of a pipe to the watchdog's stdin. Orbital owns the shutdown
grace period policy and delegates its execution to the watchdog, passing the
timeout at spawn time so the watchdog can apply it on Orbital's behalf. The
watchdog spawns the server and blocks on stdin; when the pipe closes — which
the OS guarantees on any exit, including a crash — it SIGTERMs the server and
SIGKILLs after the grace period. Orphan protection requires no modification to
the server binary.

On launch, before building anything else, `AppDelegate` asks
`App.alreadyRunningInstance()` — which wraps a check against
`NSRunningApplication.runningApplications(withBundleIdentifier:)`, macOS's own
process registry — to detect a second instance. If found, it activates the
existing instance and quits. If the port is taken by something else —
`isPortFree`, in `OrbitalCore/Port.swift` — it shows an error. Single-instance
is enforced without IPC or lock files.

`isPortFree` probes by `connect()`, not `bind()`. The obvious approach —
binding our own end to `127.0.0.1` with `SO_REUSEADDR` — missed a foreign
listener bound to the wildcard address `0.0.0.0`, since BSD lets the two
binds coexist under that option; dropping `SO_REUSEADDR` only swapped which
address it missed, and reintroduced false positives from the previous run's
own `TIME_WAIT`. `connect()` instead asks the exact question Orbital depends
on — does anything answer a loopback client on this port — which is also
what the health check and web view do moments later, and it's immune to
`TIME_WAIT`. The connect is non-blocking with a short bounded wait via
`poll()`, not a plain blocking call: a socket that's been `bind()`'d but
never `listen()`'d on drops an incoming SYN instead of refusing it, so a
blocking probe against that state retries via normal TCP retransmission and
can hang for tens of seconds — long enough to freeze the app on launch. On
timeout, `isPortFree` conservatively reports the port taken, since it can't
prove otherwise. One accepted blind spot: a listener bound only to some
other interface's specific address is invisible to a loopback probe — but
it's also unreachable by Orbital's client, and only conflicts if the
wrapped server itself binds the wildcard, in which case the server's own
bind failure and the unexpected-exit alert cover it. The check is
inherently racy too: the port can be claimed again before the caller acts
on the answer — a time-of-check-to-time-of-use (TOCTOU) gap. The window is
tiny and the failure mode benign: if our own server loses the race, its
bind fails and the unexpected-exit alert points at the log.

`Client`'s health probe (`waitUntilReady`) is used only for its real job:
polling after launch to know when the server is ready. If the server later
exits on its own, Orbital surfaces a critical alert pointing at the server
log and quits, rather than leaving an empty window behind. A 2xx response
doesn't prove the responding process is the wrapped server, only that
something is — Orbital loads whatever answers at the health-confirmed URL.

One invariant threads through launch and shutdown: once a fatal alert's
`runModal()` is on the stack, AppKit's nested run loop stops servicing the
main *dispatch* queue, so anything delivered via `DispatchQueue.main.async` —
including AppKit's own `.terminateLater` completion — silently stalls. Every
callback that might fire during or before such an alert (`Client`'s health
probe, `ServerWatchdog`'s termination handler) hops to the main thread with
`RunLoop.main.perform` instead, and `applicationShouldTerminate` blocks
synchronously on `ServerWatchdog.stop()` and always returns `.terminateNow`,
never `.terminateLater`, sidestepping the stalled queue entirely. An earlier,
asynchronous version of shutdown hung on quit whenever termination was
initiated from a run-loop callout — keep this in mind before adding any new
async completion to the launch or shutdown path.

Before the first successful navigation, `ViewController` shows a spinner
and status text (set via `AppDelegate`'s `showStatus`) in place of the web
view; `Client` reaching 2xx only starts that navigation, so the loading
screen persists past the health check until the page itself finishes
loading. `ViewController` also enforces web-view policy: same-origin
navigation (127.0.0.1:port), `about:`, and `blob:` URLs stay in the window;
everything else opens in the default browser; `Content-Disposition:
attachment` becomes a download to `~/Downloads`; JS dialogs map to native
`NSAlert`; an HTML `<input type="file">` gets WKWebView's native open panel
for free, with no JS bridge. `target="_blank"` and `window.open` follow the
same routing — same-origin loads in place, external goes to the browser — and
no second web view is ever created. No JS bridge is wired — enforced by
absence, not by an active block. `ViewController` also owns the View-menu
actions that need web-view state: Back/Forward (enabled only when history
exists) and zoom. Reload and Enter Full Screen need no such state, so they
skip ViewController entirely and reach `WKWebView`/`NSWindow` directly through
the responder chain — the same route the Edit menu's Cut/Copy/Paste already
take.

In development, `orbital/make-dev-app.sh <app-dir>` builds a debug bundle and
execs it directly, in place of `swift run`. There is no unbundled mode and no
diverging code path: `Bundle.main` is always populated, in development
exactly as in a packaged app — mirroring how Electron always runs inside some
real bundle (its own generic one in development, the packager's stamped one
once built) rather than fabricating an identity for a bare binary. The dev
script stamps a fixed dev bundle identifier and name onto whatever
`Info.plist` it's pointed at, so dev data never collides with a real packaged
app's Application Support or Logs — and, since the app dir is now an argument
rather than hardcoded, development is no longer limited to `examples/todo`.
