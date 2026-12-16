# Integrating RsUI into an App

This guide is for **consumers** of RsUI (apps built on the framework). For working *on* RsUI itself — architecture, conventions, pitfalls — see [`AGENTS.md`](./AGENTS.md); for the API surface tour see [`README.md`](./README.md).

## Requirements

- Swift for Windows toolchain matching `swift-tools-version: 6.4`
- Windows App SDK runtime matching the version the `swift-windowsappsdk` projection targets (2.5.x today — see that package's `projections.json`)
- Dependencies resolve from the `rayman-zhao/*` forks (see `Package.swift`); pin with your own committed `Package.resolved`

## 1. Package setup

Reference RsUI by branch today (version-based references are blocked until the dependency chain is tagged — see the note below):

```swift
dependencies: [
    // ⚠️ branch-based on purpose; see "Version-based consumption" below
    .package(url: "https://github.com/rayman-zhao/RsUI", branch: "main"),
],
targets: [
    .executableTarget(
        name: "MyApp",
        dependencies: [.product(name: "RsUI", package: "RsUI")],
        resources: [.process("Assets")],   // your Localizable.xcstrings, icon, .rc/.res
        linkerSettings: GUILinkerSettings  // see §2 — required
    ),
]
```

**Commit your own `Package.resolved`** so builds are reproducible between `swift package update` runs — with a `branch: main` requirement, every manual update silently absorbs everything on main, including breaking changes (announced per RsUI tag in [`CHANGELOG.md`](./CHANGELOG.md), but a branch reference does not stop at tags).

### Version-based consumption (currently blocked)

SPM rejects `from: "0.1.0"` on RsUI today:

> package 'rsui' is required using a stable-version but 'rsui' depends on an unstable-version package 'swift-cwinrt'

Stable-versioned packages may only depend on stable-versioned packages, and RsUI's seven dependencies (`swift-cwinrt`, `swift-windowsfoundation`, `swift-uwp`, `swift-windowsappsdk`, `swift-winui`, `swift-cppwinrt`, `RsFoundation`) are all `branch: main` references to the `rayman-zhao/*` forks. Enabling semver consumption requires tagging all forks and switching RsUI's manifest to version requirements — tracked as upstream work.

## 2. Executable linker settings (required)

GUI executables must copy the linker block from RsUI's own `Package.swift`:

```swift
let GUILinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "/SUBSYSTEM:WINDOWS"], .when(configuration: .release)),
    .unsafeFlags(["-Xlinker", "/ENTRY:mainCRTStartup"], .when(configuration: .release)),
    .unsafeFlags(["-Xlinker", "path/to/YourApp.res"]),   // compiled Win32 resources
    .unsafeFlags(["-Xlinker", "/MANIFEST:EMBED", "-Xlinker", "/MANIFESTINPUT:Path/To/YourApp.exe.manifest"]),
]
```

Without `/SUBSYSTEM:WINDOWS` a release build flashes a console window; without `mainCRTStartup` the release entry point is wrong. The `.res` carries your icon and version info (compile the `.rc` with `rc.exe`; no regeneration step is automated yet).

**The manifest must declare `<compatibility>` / `<supportedOS>`** (copy `Samples/Assets/Compat.manifest`). Without it Windows runs the process in the legacy compatibility context and the Microsoft Pinyin IME cannot commit a composition in any WinUI text box — the pinyin letters show up, but Space does not convert them. Keep DPI awareness out of an embedded manifest in Debug: `swift-windowsappsdk` sets it through `SetProcessDpiAwareness` under `#if DEBUG`, which fails with `E_ACCESSDENY` once a manifest has already set it; a shipped app can carry DPI in an external `<exe>.manifest` next to the exe instead.

## 3. Entry point

```swift
import Foundation
import RsUI
// @main's main() witness lives in WinUI.SwiftApplication; without this import Swift 6.4 warns
import WinUI

@main
class MyApp: App, @unchecked Sendable {
    // Single-instance key = "\(groupName)/\(productName)".
    override class var groupName: String { "MyCompany" }
    override class var productName: String { "MyApp" }
    override class var resourceBundle: Bundle { .module }   // your .xcstrings live here

    override class var modules: [any Module] { [HomeModule(), ...] }
}
```

Leave `modules` out for an app without modules (the default is `[]`; the window then opens the built-in Settings page). If your executable target opts into `.defaultIsolation(MainActor.self)` (as `SampleApp` does), also declare `nonisolated required init() { super.init() }` — otherwise the synthesized `MainActor` override conflicts with the inherited nonisolated required initializer.

Facts your app inherits:

- **Single instance** keyed on `"\(group)/\(product)"`. A second launch redirects its activation args to the primary and exits. The JumpList "New Window" entry (`--new-window`) is handled through this redirect → `App.onActivated` opens a fresh `MainWindow`.
- **Preferences** persist under the app-support directory `…/<group>/<product>/` (via RsFoundation `JSONPreferences`).
- **Route restoration**: the last visited page URL is persisted and reopened on launch.

## 4. JumpList icon contract

The taskbar JumpList entry uses `App.context.iconAppxUri`, which resolves to **`<productName>.ico` inside your resource bundle, expected under the package root (exe directory)**. Concretely:

- Name your icon file exactly `\(productName).ico` (e.g. product `"MyApp"` → `MyApp.ico`).
- If the icon is missing or not under the package root, `iconAppxUri` returns `nil` with a warning log and the JumpList entry simply has no logo — nothing crashes, but check the log if the logo doesn't show.

## 5. Localization key contract

RsUI is a library: **its user-facing strings are looked up in *your app's* `.xcstrings` tables** through `App.context.tr`. Missing keys fall back to the key text itself (English). Your tables must provide:

**`App.xcstrings` table** — your app's display names, keyed by identity: `productName` (the window title and the title of the Settings About card) and `groupName` (the copyright holder on that card). Without these keys the raw identity strings are shown.

**Root table (`Localizable.xcstrings`)** — shell & control strings:

| Key | Where |
|-----|-------|
| `newWindow` | JumpList "New Window" display name |
| `Back`, `Forward`, `Search ...` | shell title bar |
| `CloseOthers` | tab-strip "close others" button |
| `Expand or collapse` | `SettingsGroup` expand toggle |
| `OK` | `WindowContext.showDialog` fallback close button |
| `No results found` | title-bar search box, when no module has a suggestion |
| `All`, `Search Results`, `Searching…`, `No results found for “%@”` | the framework's search results page (`rs://ui/search`) |

`ViewerChromeMode`, `ViewerLeftPane` and `ViewerRightPane` are in `Samples/Assets/Localizable.xcstrings` as well, but no code looks them up.

**`SettingsPage.xcstrings` table** — the entire built-in settings page (11 keys: personalization / theme — the item names are looked up by `AppTheme` raw value, keys `Light`, `Dark`, `Auto` / language / about header; the About card's expanded items come from modules and carry their own strings). Copy `Samples/Assets/SettingsPage.xcstrings` from the RsUI repo as your starting point and translate. **If you don't ship this table, the settings page renders in English.**

## 6. Module & page author rules (the short list)

- **`Page.content` is re-evaluated on theme/language change.** Never store UIElements across content rebuilds and never assume a previous build's element tree is still valid — build fresh every time (see `FullscreenPage` for the "store only what's currently mounted" pattern). Localize inside `content` so strings refresh.
- **`startObserving` returns a cancellable `Task`.** If you observe inside `content` (recommended), cancel the previous tasks first so stale tasks stop updating detached controls — see `AppearancePage` for the full MVVM pattern (`@Observable` view model, event handlers only touch the view model).
- Cache a `WindowContext`? Rebind it in `windowContextDidChange(to:)` (fires on fullscreen toggle and window changes).
- **`Page.url` / `Page.title` are never optional — a late value is a placeholder plus a call.** The framework reads both whenever it needs them (tab header, nav-item highlight, `openOrFocus` dedup, last-visited URL). When a page's `url` or `title` changes — including the real value arriving after an async load — call `context.updateInfo(of: self)`: the header of the tab showing the page is refreshed (background tabs included) and, while the page is on display, the navigation selection and the last-visited URL follow; nothing is rebuilt. `context.update(self)` (formerly `updateView(of:)`) does that on top of rebuilding the page's view — use it for header/content shape flips only, it costs a full rebuild. Keep a placeholder meaningful (the file name, a `rs://…/new` route that resolves to the same destination). An in-place URL change redirects the current history entry (Back returns to the same page with its new URL) — open a new page through `context.open(url)` when Back should return to the previous entry.
- Pane on top, or the title bar's own back button instead of Back and Forward? Set `context.navigationStyle = NavigationViewStyle(orientation:buttons:)`. It is applied to that one window at once and never persisted: assign the saved value in `navigationViewMenuItems(in:)` (it runs for every window) and again wherever your settings change it.
- Searching: return `[SearchResult]` (title + URL, optional subtitle and image for the tiles) from `searchSuggestions(for:in:)` — it is asked on every keystroke and shown in the title-bar box's list (a repeated title is dropped); choosing one opens its URL. On Enter without a choice the framework opens its own results page (`rs://ui/search?q=…`) and runs every module's `async searchResults(for:in:) -> [SearchResultGroup]` concurrently: the page shows "Searching…" until the first module returns, then that module's groups as filter tabs over a tile grid (a thin progress bar while others are still running), and keeps adding the rest in module order — do the slow part inside the hook with `await`. When every module returned nothing, the modules' `searchEmptyView(for:in:) -> SearchEmptyView?` (title + content) are shown: several as tabs, one alone without a tab bar. You write no results page and no route. Ctrl+F moves focus to the box.
- WinRT calls in event handlers: `try?` or do-catch-to-log; Swift errors must not cross COM callback boundaries.
- Custom dialogs: parent them to the host window and pin `requestedTheme` from the host window's `actualTheme` — the popup layer does not inherit the app theme (RsUI does this internally for `WindowContext.showDialog`; your own dialogs need the same treatment).
- URL routing: `rs://{moduleId}/{path}`; support the bare root as the module landing page.

## 7. Known limitations to code around

- The theme setting is written only by the built-in Settings page, and `AppContext.theme` is package-internal, so an app cannot switch the theme programmatically. `auto` follows the system theme; read the effective value from `AppContext.isThemeDark` instead of comparing the setting.
- Tab tear-out is disabled; use `App.context.openNewWindow(with:)` for multi-window flows.
- `PageControl` is internal — build your own host composition if you need `PageFrame`/`PageTabView` outside the provided `MainWindow` shell.
- GridView marquee selection is O(n) per pointer-move; keep item counts moderate until measured.
