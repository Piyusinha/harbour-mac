# Harbor Extension SDK

Everything in the dock beyond apps is an extension, including the built-in widgets.
An extension is **a folder with a `manifest.json`** plus one of:

| Runtime | You write | Compile? | Good for |
|---|---|---|---|
| `script` | any executable (sh, Python, Node…) that prints JSON or SwiftBar-style text | no | numbers, lists, status, quick tools |
| `web` | `index.html` + CSS/JS, talks to Harbor via `window.harbor` | no | custom visuals, charts, anything HTML |
| `native` | a SwiftUI view in a `.bundle` built against `HarborSDK` | yes | full SwiftUI, Harbor services, dock items |

Install by dropping the folder into `~/Library/Application Support/Harbor/Extensions/`
(Settings › Extensions › *Open Extensions Folder*), or *Install from Folder…*.
Turn on **developer mode** in Settings › Extensions to reload an extension whenever a file in its folder changes.

Examples live in [`Examples/`](../Examples): `uptime` (JSON script), `battery` (SwiftBar text, a `bash=` action),
`drop-zip` (script with tap and drop hooks), `world-clock` (web, `harbor.onTap`), `hello-native` (native template)
and `claude-hooks`.

## Quick start (the `harbor` CLI)

`harbor` scaffolds, checks, runs and installs extensions from the terminal. Build it once from the
Harbor repository (it needs only Foundation, so it also builds on Linux) and put it on your `PATH`
as `harbor` (the SwiftPM product is called `harbor-cli` so it can't clash with the `Harbor` app
binary on a case-insensitive disk):

```sh
swift build -c release --product harbor-cli
ln -sf "$(swift build -c release --show-bin-path)/harbor-cli" /usr/local/bin/harbor
```

```sh
harbor new script "Coffee Counter"      # or: web, native   → ./coffee-counter/{manifest.json, widget.sh}
harbor validate coffee-counter          # the same checks Harbor runs (errors block loading)
harbor run-script coffee-counter        # run it once and show what the tile would draw
harbor run-script coffee-counter --tap  # try the tap hook, then the refresh after it
harbor dev coffee-counter               # install, then reinstall + reload on every save (Ctrl-C stops)
```

| Command | Does |
|---|---|
| `harbor new <script\|web\|native> <name> [--id ID] [--dir PARENT] [--harbor-repo PATH]` | a folder named after `<name>` with a manifest and an entry that already uses the tap and drop hooks. Native: `Package.swift` (for Xcode), `Sources/<Name>/<Name>.swift` and `build.sh` |
| `harbor validate <folder>` | runs `ManifestValidator` like Harbor's scanner (incl. `actions` commands and escaping symlinks); exit code 1 on errors |
| `harbor run-script <folder> [--kind K] [--size S\|M\|L] [--tone T] [--set key=value]… [--tap [--item N]] [--drop FILE…] [--json]` | runs a script extension once with the environment, timeout and output caps Harbor uses, prints the parsed output (or `--json`), stderr, and what a tap or drop would do. `HARBOR_SUPPORT_DIR` is a temporary folder unless `--support-dir` |
| `harbor install <folder> [--no-reload]` | validates, then copies into `~/Library/Application Support/Harbor/Extensions/<id>` (replacing an older copy), like *Install from Folder…* |
| `harbor reload <id \| folder \| --all>` | asks the running Harbor to reload (macOS: distributed notification `app.harbor.reload-extension`, object = the id or `*`). Harbor honours it only while **developer mode** is on; a new folder is scanned first |
| `harbor dev <folder> [--interval s]` | `install` + `reload` now and whenever a file in the folder changes (polling, so it works anywhere) |

`--extensions-dir DIR` (or `HARBOR_EXTENSIONS_DIR`) points `install`/`dev` somewhere else; `--harbor-version` sets the
version `minHarborVersion` is checked against. Then turn on **developer mode** in Settings › Extensions, add the
widget from the gallery, and edit: every save reloads it (see *Developer mode* below).

## manifest.json

```json
{
  "id": "com.example.github-stars",
  "name": "GitHub Stars",
  "version": "1.0.0",
  "author": "Jane",
  "description": "Stars on your repos.",
  "icon": "star.fill",
  "runtime": "script",
  "entry": "stars.sh",
  "minHarborVersion": "1.0.0",
  "permissions": ["runScript", {"network": ["api.github.com"]}],
  "widgets": [
    { "kind": "stars", "name": "Stars", "sizes": ["S", "M", "L"], "defaultSize": "S",
      "refreshInterval": 300, "variants": ["compact", "detailed"], "icon": "star" }
  ],
  "dockItems": [ { "kind": "quick", "name": "Quick action", "symbolName": "bolt" } ],
  "actions": { "onTap": "stars.sh --open", "onDrop": "stars.sh --drop" },
  "settings": [
    { "key": "user", "label": "GitHub user", "type": "text", "default": "octocat", "help": "Whose repos to count" }
  ]
}
```

| Field | Required | Notes |
|---|---|---|
| `id` | yes | reverse-DNS, unique. `harbor.*` is reserved for built-ins. |
| `name`, `version` | yes | `version` is semver (`1.2.0`, `2.0.0-beta.1`). |
| `runtime` | no | `script`, `web` or `native`. If omitted it is inferred from `entry`: `.html` → web, `.sh`/`.py`/`.js`/`.rb`/… → script, anything else → native. |
| `kind` | no | `widget`, `stack` or `tool`: the label on gallery cards and in the permission sheet. Default: Widget if it has widgets, else Tool. |
| `minHarborVersion` | no | oldest Harbor that can run it (alias: `minHarbor`). Too new → **Incompatible**. |
| `entry` | yes* | script file, HTML file or `.bundle`, relative to the folder; `..` and absolute paths are rejected. |
| `permissions` | no | see below. Anything undeclared is blocked. |
| `widgets` | one of | each needs a unique `kind`, `sizes` ⊆ `S`,`M`,`L`, a `defaultSize` from that list. `refreshInterval` (seconds, ≥ 1) drives script widgets. |
| `dockItems` | one of | icon-sized items (native and script; a script item shows its `symbolName` and runs the hooks). |
| `actions` | no | tap and drop hooks: `onTap`, `onDrop` (a command for script extensions, `true` for web/native), `refresh` (default true). See *Taps and drops*. |
| `settings` | no | generates a form in Settings. Types: `text`, `number`, `toggle`, `choice` (+`choices`), `color` (hex), `path`, `secret`. Aliases: `int`/`integer`/`double` → number, `bool`/`boolean` → toggle, `string` → text. |

Validation errors (shown in Settings with a red **Error** pill) block loading; warnings don't.

**Short form** (as drawn on the SDK design board): an extension with one widget can skip `widgets` and give
`sizes` (+ optional `defaultSize`, default the first size) and `"refresh": {"every": seconds}` at the top level.
Harbor turns that into one widget with kind `main`, named after the extension:

```json
{
  "id": "com.tidepool.clipboard-shelf", "name": "Clipboard shelf", "version": "1.4.0",
  "kind": "stack", "entry": "ClipboardShelf", "sizes": ["S", "M", "L"], "minHarbor": "0.3",
  "permissions": ["clipboard", "accessibility"], "refresh": { "every": 2 },
  "settings": [ { "key": "limit", "type": "int", "default": 20, "label": "Items to keep" } ]
}
```

An explicit `widgets` array always wins over the short form, and Harbor always writes the canonical form.

## Sizes

In the dock a widget is one row tall; the size sets its width: **S** = 1 cell, **M** = 2 cells, **L** = 3 cells
(plus the gaps between them), like WidgetKit families laid on their side. The cell is the dock's widget unit
(≈ 1.2 × icon size in two-row mode). At an 80 pt row: S = 80 × 80, M = 172 × 80, L = 264 × 80.
Corner radius is 25 % of the height, so tiles stay concentric with the dock; Harbor draws the background
for the chosen tone (Light, Dark, Glass, Colorful) and insets your content by `metrics.padding`.
A size your widget doesn't list falls back to the nearest one it does (ties go to the smaller size).

## Lifecycle

Every widget moves through: **placeholder → loading → ready**, or **empty** / **error**. Harbor draws every
state except *ready* itself, so a slow or broken extension never breaks the dock. Your view stays alive
(invisible) in those states so it can report the next phase.

- *placeholder* (before the first load): a skeleton tile, a rounded square plus three bars from M up.
- *loading* (your load is running): a spinner, plus "Loading…" from M up.
- *empty*: a grey tray icon beside your message (e.g. "Nothing playing").
- *error*: a red warning icon, "Couldn't load" and your message, and a **Retry** capsule that reloads the extension.
- *ready*: your view.

Report the phase: SwiftUI `.widgetPhase(.empty("Nothing playing"))`; web `harbor.empty("…")`;
script: print `{"empty": "…"}` or `{"error": "…"}` (a failing script becomes an error automatically).
Native extensions can let `WidgetLoader` do it (see below).

In Settings › Extensions › Installed each extension shows a pill (**Installed**, **Update**, **Needs permission**,
**Disabled**, **Incompatible**, **Error**) and one action: Open, Update, Review…, Enable, Retry or Re-enable.

## When an extension misbehaves

**Stopped responding.** Harbor counts failures of each extension from the Extensions folder: `activate` throwing
(or the runtime failing to load), a script running past its 10 s timeout, a script that can't start or exits
non-zero without printing anything, and a web widget whose WebKit content process dies. **Three failures within
five minutes** (the limits VS Code uses for its extension host) turn the extension off: its pill says **Error**,
the note reads "Stopped responding 3 times, so Harbor turned it off", and the row offers **Re-enable**, which also
forgets the failures. The failure times are saved with the extension's state, so a crash loop across Harbor
launches is caught too. Built-ins are never turned off this way. A script that prints `{"error": "…"}`, or text
on a non-zero exit, is reporting an error, not failing: that never counts. While developer mode is on, failures
are only logged, so iterating on a broken extension doesn't get it switched off.

**Safe Mode.** Hold **⇧ Shift** while Harbor starts, or let it quit unexpectedly twice in a row (a session that
runs two minutes counts as stable and resets the count), and Harbor starts in Safe Mode: every extension from the
Extensions folder is paused for that session, built-ins keep working, and nothing about your extensions'
enabled/disabled state changes. Settings › Extensions and the menu bar menu show "Safe Mode — extensions paused"
with **Restart Normally**, which starts the paused extensions again (without quitting) and resets the crash count.


## Permissions

Declared in the manifest, shown in the permission sheet when the extension is installed or turned on, and
revocable per item in Settings. Built-in widgets are trusted; opt-in built-ins (Claude Code Status) ask like
any other extension.

| Permission | JSON | Gives you |
|---|---|---|
| Run script | `"runScript"` | required for `script` extensions |
| Network | `{"network": ["api.example.com", "*.example.org"]}` | web widgets may load only these hosts (others are blocked). Hosts are bare names (`*.` prefix allowed), no scheme, port or path. `"network"` alone = any host (discouraged) |
| Now playing | `"mediaControl"` | `context.services.nowPlaying` |
| System stats | `"systemStats"` | `context.services.systemStats`, `runningApps` |
| Location | `"location"` | `context.services.weather` |
| Calendar | `"calendar"` | `context.services.calendar` |
| Accessibility | `"accessibility"` | `context.services.appControl` |
| Microphone | `"microphone"` | declared for transparency (record and recognise speech); Harbor's own macOS microphone prompt still applies |
| Notifications | `"notifications"` | `context.notify(title:body:)` |
| Local socket | `{"localSocket": "name"}` | receive events from tools on this Mac |
| Others | `"reminders"`, `"clipboard"`, `{"fileRead": ["~/Notes"]}`, `{"automation": "com.apple.Music"}`, `"screenRecording"` | declared for transparency; enforce in your own code |

Services you weren't granted are `nil` in `ExtensionContext.services`. Only permissions your current manifest
declares count: a grant made for an older version doesn't carry over to a permission you dropped and re-add.

## Script runtime

Harbor runs `entry` (directly if executable, else with `/bin/sh`) in the extension folder every
`refreshInterval` seconds while the widget is visible, with a 10 s timeout (SIGTERM, then SIGKILL a second
later), at most 256 KB of stdout and 64 KB of stderr (past that the script is stopped and its output cut),
no arguments (hooks get theirs, see *Taps and drops*), stdin from `/dev/null`, and a minimal environment:

| Variable | Value |
|---|---|
| `HARBOR_SIZE` | `S`, `M` or `L` |
| `HARBOR_TONE` | `light`, `dark`, `glass`, `colorful` |
| `HARBOR_CONFIG_JSON` | settings (defaults < user settings < per-widget config) as JSON |
| `HARBOR_WIDGET_KIND`, `HARBOR_EXTENSION_ID`, `HARBOR_SUPPORT_DIR`, `HARBOR_VERSION` | |
| `HARBOR_EVENT`, `HARBOR_DROPPED_COUNT` | only in hook runs: `tap` or `drop`, and the number of dropped files |

`PATH` includes `/opt/homebrew/bin` and `/usr/local/bin`. Your other environment variables are not passed.
The script runs in its own process group: when it exits or times out, Harbor kills everything left in that
group, so don't leave background processes running (start long-lived helpers with `launchd` instead).

**JSON output**

```json
{ "title": "Uptime", "value": "3d 4h", "subtitle": "since Dec 1", "symbol": "clock", "color": "#30D158",
  "progress": 0.42, "badge": "2", "href": "https://example.com",
  "items": [ { "title": "Load", "value": "1.2", "symbol": "cpu", "progress": 0.3, "color": "#0A84FF", "href": "…" } ] }
```

**Status pills** (above an app's dock icon, like "Exporting · 42 %"): add `status`, an object or an array of
up to 8 objects. `app` (alias `bundleID`) is the app's bundle id; `text` (up to 28 characters), `tone`
(`neutral`, `accent`, `success`, `warning`, `critical`) and `symbol` (SF Symbol) are optional. A symbol with
no text draws a small corner chip (a build tick or cross). An entry with no text and no symbol, or
`"clear": true`, removes that app's pill. Pills stay until you clear them or Harbor quits, so clear them
when the work finishes. `Examples/uptime` puts a warning pill on Activity Monitor while the Mac is busy.

```json
{ "title": "Build", "value": "OK",
  "status": [ { "app": "com.apple.dt.Xcode", "text": "", "symbol": "checkmark", "tone": "success" },
              { "app": "com.apple.FinalCut", "text": "Exporting · 42 %", "tone": "accent" } ] }
```

**SwiftBar-style text** (same format as BitBar/SwiftBar plug-ins): header lines, `---`, body lines.
The first header line is the title, the second the subtitle, body lines become items (`--` sub-items are
flattened). Parameters after `|`: `sfimage`, `color` (hex), `progress` (`0.4` or `40%`), `value`, `badge`, `href`,
and SwiftBar's actions `bash=PROGRAM param1=… param2=… refresh=true` (alias `shell=`; `terminal=` is ignored,
Harbor never opens Terminal). JSON output takes the same as `"bash": "toggle.sh", "params": ["on"], "refresh": true`,
on the top level or on an item.

```
21° | sfimage=sun.max color=#FF9F0A progress=0.5
Sunny in Lisbon
---
Wind | value="12 km/h" sfimage=wind
```

Templates: **S** shows symbol + value/title (a ring if `progress` is set); **M** adds up to 3 items;
**L** shows a title row, progress bar and up to 4 items with bars. Clicking runs the line's (or the widget's)
`bash=` action or opens its `href`, else runs `actions.onTap` (see *Taps and drops*).

## Web runtime

`entry` loads in a `WKWebView` with read access to the extension folder only, a transparent background,
no persistent website data, and navigation outside the folder blocked (links go to the browser).
`window.harbor` exists before your scripts run:

```js
harbor.size; harbor.tone; harbor.kind; harbor.accent; harbor.width; harbor.height; harbor.padding
harbor.config            // resolved settings
harbor.ready(); harbor.loading(); harbor.empty("msg"); harbor.error("msg")
harbor.setBadge("3")                       // badge on the widget
harbor.setBadge("3", "com.apple.mail")     // badge on an app icon
harbor.setProgress(0.4, "com.apple.Safari")// progress ring on an app icon
harbor.setStatus("Exporting · 42 %", "com.apple.FinalCut")             // pill above an app icon
harbor.setStatus({ text: "", symbol: "checkmark", tone: "success" }, "com.apple.dt.Xcode")  // corner chip
harbor.setStatus(null, "com.apple.FinalCut")                          // clear it
harbor.openURL("https://…")
harbor.store.get(key); harbor.store.set(key, value)   // persisted per extension
harbor.onUpdate(info => { … })             // size/tone/config changed
harbor.onTap(e => { … })                   // a click on the page, or Return/VoiceOver on the tile
harbor.onDrop(e => { e.paths; e.names })   // files dropped on the tile (manifest "actions": {"onDrop": true})
harbor.log("message")
console.log("…")                           // also shown in the developer log panel (as are uncaught errors)
```

`<html>` gets `data-size`, `data-tone`, `data-kind`, and CSS variables `--harbor-accent`, `--harbor-padding`.
If you never call a phase function, the widget becomes *ready* when the page loads.

## Native runtime

> **Native extensions run inside Harbor with your full user rights.** Permissions only decide which Harbor
> services the context hands over; the code itself can do anything Harbor can. Harbor loads a bundle only if it
> is code-signed (ad hoc is fine) and not quarantined (see *Security for extension authors*).

A `.bundle` whose `NSPrincipalClass` subclasses `HarborExtensionPrincipal` and returns a `HarborExtension`:

```swift
import SwiftUI
import HarborSDK

@objc(MyPrincipal) final class MyPrincipal: HarborExtensionPrincipal {
    @MainActor override func makeExtension() -> HarborExtension? { MyExtension() }
}

@MainActor final class MyExtension: HarborExtension {
    let manifest = ExtensionManifest(id: "com.example.mine", name: "Mine", version: SemanticVersion(1),
                                     runtime: .native, entry: "Mine.bundle",
                                     widgets: [WidgetContribution(kind: "main", name: "Mine")])
    func activate(context: ExtensionContext) async throws { /* start services */ }
    func deactivate() { /* stop */ }
    func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        AnyView(MyView().widgetPhase(.ready))
    }
}

struct MyView: View {
    @Environment(\.harborWidget) var widget   // size, metrics, tone, accent, primary/secondary colours, scale
    var body: some View { Text("Hi").font(.widgetRounded(17, scale: widget.scale)).foregroundStyle(widget.primary) }
}
```

`HarborExtension` also offers `makeDockItemView`/`performDockItemAction` (icon-sized items),
`makeSettingsView` (custom settings; otherwise a form is generated from `manifest.settings`) and the
interaction hooks `handleTap(kind:context:)`, `handleDrop(urls:kind:context:) -> Bool` and `acceptsDrop(kind:)`
(see *Taps and drops*).
`ExtensionContext` gives you `storage` (persisted key-value), `supportDirectory`, `settings` +
`observeSettings`, `services`, `logger`, `notify`, `setBadge`/`setProgress`/`setStatus` for app icons, `reloadWidgets()`,
and `showTransientWidget(kind:size:)` / `hideTransientWidget()`: one of your widgets leads the dock's widget group
for as long as it matters (Dictation while it listens), without a place in the user's layout. It isn't saved, isn't
shown in edit mode or when the Space already has that widget, keeps an auto-hiding dock shown, and goes away when
your extension stops. A Medium or Large widget rests Small and opens on hover.
`setStatus(AppStatus(text: "Exporting · 42 %", tone: .accent), forAppBundleID: "com.apple.FinalCut")`
shows a pill above the icon (`AppStatus(text: "", tone: .success, symbolName: "checkmark")` draws a corner
chip; `nil` clears). Web pages use `harbor.setStatus(…)` and scripts print a `status` object (see above).
`SimpleExtension(manifest:widget:)` is a shortcut for one-view extensions. Modifiers:
`.widgetPhase(_)`, `.widgetBadge(_)`, `.widgetContentMarginsDisabled()` (edge-to-edge art).

**Loading data**: `WidgetLoader` runs an async load and reports placeholder → loading → ready/empty/error for you
(a thrown error's description becomes the error message; Retry reloads the extension and runs it again):

```swift
func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
    AnyView(WidgetLoader(id: context.size, load: {
        let items = try await shelf.items()
        return items.isEmpty ? .empty("Copy something to fill the shelf") : .value(items)
    }) { items in ShelfView(items: items) })
}
```

Once a load has produced a value, re-running it (the `id` changed) keeps that value on screen in the *ready* phase
until the new result arrives, with no spinner on every refresh (stale-while-revalidate). Only the first load shows
*loading*. A failed reload still shows the error tile with Retry.

**Design-board names**: the SDK board sketches the protocol as `init(context:)`, `load() async throws -> TileState`
and `tile(size:state:)`. In this SDK that is `activate(context:)` + `makeWidgetView(kind:context:)` +
`WidgetLoader`/`.widgetPhase`; `TileSize` and `TileState` are type aliases of `WidgetSize` (`.small`/`.medium`/`.large`)
and `WidgetPhase`. The board's `onTap`/`onDrop(urls)` are `handleTap(kind:context:)` and
`handleDrop(urls:kind:context:)`.

**Folder layout**: the board shows `~/Library/Harbor/Extensions/<name>.harborext` built with `swift build`. Harbor
currently uses `~/Library/Application Support/Harbor/Extensions/<folder>` and loads a prebuilt `.bundle`
(see Building).

**Building**: see `Examples/hello-native/build.sh`. The bundle is compiled against Harbor's modules but
linked with `-undefined dynamic_lookup`, so SDK symbols resolve from the running Harbor (linked with
`-export_dynamic`) and there is exactly one copy of each SDK type. Consequences: build with the same Swift
compiler as Harbor; the SDK major version must match (`HarborSDKInfo.version`); a loaded bundle can't be
unloaded, so after rebuilding a native extension restart Harbor (developer mode warns about this).

**Developer mode** (Settings › Extensions › "Reload extensions when files change"): script and web extensions
reload in place when a file in their folder changes (and when `harbor reload <id>` or `harbor dev` asks); their tiles carry a blue **DEV** tag while it is on.
Each reload shows a small glass HUD just above the dock: "Reloaded World Clock in 0.4 s", or "Couldn't reload
World Clock" with the reason. An extension's detail page then has a **Log** panel: the last 500 lines from its
`context.logger`, its script's stderr, and its web page's `console.log/info/warn/error/debug`, uncaught errors and
unhandled promise rejections (at most 100 console lines a second are forwarded), with **Copy** and **Clear**.
Lines are kept in memory only.

## Taps and drops

A tap is a click on the tile that your own view doesn't handle, or Return / VoiceOver activation of the focused
tile. A drop is files dragged from Finder onto the tile. The dock only highlights and accepts drops on tiles of
extensions that declare `"onDrop"` in `actions` (or, for built-ins, override `acceptsDrop`), and not in edit mode.

```json
"actions": { "onTap": "widget.sh --tap", "onDrop": "widget.sh --drop", "refresh": true }
```

| Runtime | Tap | Drop |
|---|---|---|
| `script` | the tapped line's `bash=`, then its `href`; then the widget's `bash=`, then `href`; then the `onTap` command | the `onDrop` command, with each dropped file's absolute path appended as one more argument (at most 256) |
| `web` | `harbor.onTap(fn)`: page clicks, plus host taps from the keyboard/VoiceOver. `"onTap": true` documents it | `harbor.onDrop(fn)` gets `{type: "drop", paths, names}`; needs `"onDrop": true`, which also stops the web view taking the files itself |
| `native` | `handleTap(kind:context:)`; `context.widget` is the widget instance (nil for dock items, whose default calls `performDockItemAction`) | `handleDrop(urls:kind:context:) -> Bool`; offered when `acceptsDrop(kind:)` (default: `"onDrop"` in the manifest) |

**Script hook commands** name a program in the extension folder (`widget.sh`, `./bin/tap.py`) followed by
arguments. Words are split like a shell would (`'single'`, `"double \"quoted\""`, `back\ slash`) but nothing is
run through a shell: `$VAR`, `*`, `|`, `;`, `&&` and backticks are plain text, and dropped paths are separate
arguments however odd their names. `bash=` actions in the output may also name an absolute program
(`bash=/usr/bin/open param1=…`). Hooks run like a refresh (folder as working directory, same environment plus
`HARBOR_EVENT`, 10 s timeout, output caps, process-group cleanup), need the `runScript` grant like the widget, and
the widget runs again afterwards unless `"refresh": false` (`bash=` actions refresh only with `refresh=true`). A hook's
stdout is ignored; its stderr and a non-zero exit go to the developer log panel and don't count towards "Stopped
responding". `harbor validate` rejects hook commands that can't be parsed, leave the folder or name a missing file.

**Web pages** receive file paths and names, not contents: WebKit's sandbox still limits reads to the extension
folder. **Native** extensions get the URLs and can do anything Harbor can.

`Examples/drop-zip` zips dropped files into Downloads and reveals the zip on tap; `harbor new` templates use both hooks.

## Security for extension authors

What Harbor enforces, and what it can't:

| Runtime | Runs as | What permissions restrict |
|---|---|---|
| `web` | WebKit's sandboxed content process | everything: files outside your folder, network hosts (content rule list), Harbor services, notifications |
| `script` | **your user, unsandboxed** | only whether it runs (`runScript`, which also gates tap/drop hooks and `bash=` actions) and which Harbor services/notifications it gets. A script can read any file and reach any host you can, so `network`/`fileRead` are declarations the user reads, not limits |
| `native` | **inside Harbor, with full rights** | nothing technically: a bundle can call any API. Harbor only checks that it is code-signed and not quarantined |

- **Folder.** Everything must live inside your extension folder. `entry` can't contain `..`, start with `/` or
  `~`, or contain `\`; a symbolic link that points outside the folder blocks loading and installing.
  `manifest.json` is limited to 256 KB.
- **Web pages** can navigate only to files in the folder (links to `http(s)` open in the browser), get no
  WebRTC (it would bypass the host list), and can't open windows. Only the top-level page may call
  `window.harbor`. Bridge messages are capped at 64 KB and 100 per second (burst 200); log lines at 4 000
  characters, badges at 16, store keys at 128; `harbor.openURL` is limited to 6 per minute and to
  `http`, `https` and `mailto`. `harbor.store` holds at most 1 MB.
- **If the host list can't be applied** (invalid host or WebKit refuses the rules) the extension doesn't start.
- **Secrets.** Use a `secret` setting for tokens and passwords: Harbor keeps it in the login Keychain
  (service `app.harbor.extension-secrets`), never in settings.json or exported backups, and passes it to your
  code like any setting (`HARBOR_CONFIG_JSON`, `harbor.config`, `context.setting`). Don't give it a default,
  and don't print it (stderr and `console.*` go to the log panel).
- **Native bundles** must be code-signed (`codesign --force --sign - Mine.bundle` is enough; `build.sh` does it).
  A bundle downloaded from the internet carries `com.apple.quarantine`; Harbor refuses to load it until the
  user allows it (`registry.allowDownloadedBundle`, or `xattr -dr com.apple.quarantine <folder>`).
- **Settings import.** Importing a settings backup keeps extension settings but drops permission grants: each
  extension asks again.

## Optional built-ins

Some extensions ship inside Harbor but are off until you add them: they are listed in Settings › Extensions ›
**Discover › From Harbor** with a **Get** button (which shows the permission sheet), move to **Installed** once added,
and go back to Discover with **Remove** on their detail page (their settings are kept). In code:
`registry.register(builtin:enabledByDefault: false)`.

### Dictation (`harbor.dictation`)

Press the shortcut (default fn + left ⇧; also Right ⌥, Right ⌘, ⌃ + ⌥ or ⌥ + Space), talk, press it again: the text
is copied and pasted (⌘V) into the focused app. Esc cancels. Permissions: microphone and accessibility (the shortcut
is a `CGEventTap`, because fn never reaches `NSEvent` on Apple silicon). Speech is recognised on the Mac:
`SpeechTranscriber` on macOS 26+, `SFSpeechRecognizer` with `requiresOnDeviceRecognition` on macOS 14/15. The
`recording` widget (S, L) is shown with `showTransientWidget` while listening, writing and for 1.5 s after pasting;
you can also add it to keep a push-to-talk button. Adapted from Speak (AGPL-3.0), see THIRD_PARTY_NOTICES.md.

### Claude Code status (`harbor.claude-status`)

`Agents` (`harbor.claude-status`) is off by default. Adding it asks for
"Receive local events on socket “claude”" and notifications. Harbor then listens on
`~/Library/Application Support/Harbor/claude.sock` (created 0600, peers must be the same user, at most
8 connections at once, 256 KB per connection, 50 events a second; anything else is dropped).

1. Save the hook script: Settings › Extensions › Claude Code Status › **Save Hook Script**, or copy
   [`Examples/claude-hooks/harbor-hook.sh`](../Examples/claude-hooks/harbor-hook.sh) to `~/.claude/` and `chmod +x` it.
2. Add hooks to `~/.claude/settings.json` (**Copy Hooks JSON**, or merge
   [`settings.snippet.json`](../Examples/claude-hooks/settings.snippet.json)). Events used: `SessionStart`,
   `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `Stop`,
   `SubagentStart`, `SubagentStop`, `PreCompact`, `SessionEnd`.
3. Add the **Claude Sessions** widget (S: count, M: two sessions, L: four with last message).

States: **Working** (prompt submitted / tool running), **Needs you** (`PermissionRequest`, or a `Notification`
of type `permission_prompt`, `elicitation_dialog`, `agent_needs_input`…), **Done** (`Stop`, `idle_prompt`),
**Ended** (`SessionEnd`, hidden after 2 minutes). Silent sessions disappear after 6 hours. Options: notify when a
session needs you, and show the waiting count as a badge on your terminal's dock icon.
The hook always exits 0 and does nothing when Harbor isn't running, so it never slows Claude down.
