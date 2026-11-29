# Changelog

Notable changes to RsUI. Format follows [Keep a Changelog](https://keepachangelog.com/); versions are tagged on `main`.

## [Unreleased]

### Breaking

- **`AppConfiguration` removed — app identity is now three flat `class var` overrides**: `groupName` / `productName` / `resourceBundle` (defaults keep the framework's own identity; `modules` unchanged). `AppContext` identity-derived values (`supportDirectory`, `preferences`, `iconPath`, `iconAppxUri`) are now `@ObservationIgnored` lazy and `private(set)` — first access must postdate `bootstrap` (values cache permanently under the identity at first access; `supportDirectory`/`preferences` previously re-derived on every access).
- **`startObserving(_:onChanged:)` — `onChanged` now returns `Bool`** (all five mirrors: `Page`, `NavigationViewItem`, `ProgressBar`, `ProgressRing`, `Window`, plus the shared `startObservingChanges`). Return `false` to stop the observation from inside the callback (`true` = keep observing, `takeWhile` polarity); the loop then finishes normally. Cancelling the returned `Task` remains the out-of-band stop (e.g. teardown). Existing closures must now return `true`.
- **`Module.settingsGroup()` now returns `SettingsGroup?`** instead of `(title: String, cards: [UIElement])?`. Modules construct the group themselves, so they control `isExpandable` and the initial `isExpanded` (previously `SettingsPage` always wrapped the tuple in an expandable group). `SettingsPage` appends the returned group as-is.
- **`Module.settingsGroup()` is now `settingsGroup(in:)`** — the hook receives the `WindowContext` of the window showing the Settings page, like every other module-level hook, so a settings group can open pages or use other window services without caching a context itself. `SettingsPage` forwards its own context (obtained through `windowContextDidChange(to:)`); the default implementation still returns `nil`.
- **The About card's expanded area is filled entirely by modules — `Module.aboutItems(in:)`** replaces the framework's built-in "Dependencies & references" card, which is removed together with its hand-maintained toolchain version constant; the `SettingsPage` table loses the `Dependencies & references` key (10 keys remain). Modules return the `SettingsCard`s shown under the About header, in module order; the header itself (icon, app name, copyright line, version) stays framework-owned, and with no items from any module the card is not expandable. `SampleModule` now provides the former dependency links plus a clickable row that opens a page through the context — copy it to get the old card back.

### Behavior changes

- **`CascadeDatePicker`: month/day items are clickable from an unselected state** — clicks now fall back to the display anchor (earliest data day) for the year/month context instead of being silent no-ops (previously only year clicks worked until something was selected; the sample pages preselect, so the dead path never showed there).
- **`CascadeDatePicker`: clicking the selected day again clears the selection** (`selectionChanged` fires `nil`) — a round-trip toggle instead of the previous silent no-op.
- **`ItemsView` / `ItemsIndexView`: Home and End no longer go through `ItemsView`'s native key handling** — `ItemsViewBase` intercepts both in `PreviewKeyDown`, scrolls the viewport to the target edge instantly (no animation, both scroll axes) and moves keyboard focus to the target container once it is realized. The interception does not touch the selection: `ItemsView` updates it itself when the container takes focus, by the same rules as the native keys (Extended: a plain key replaces the selection, Ctrl only moves focus, Shift extends from the anchor; Single: select; Multiple: Shift ranges only). Why: the native path starts a `StartBringIntoView` on the target and moves focus only after it completes. `UniformGridLayout` re-measures element 0 on every layout pass and force-creates it when it is not realized, so once the viewport leaves the top every layout pass runs that create/recycle cycle, and the pending bring-into-view of a Home jump never completes — in a long list, Home after End hangs the UI thread. Element 0 is still rebuilt once per layout pass while it is not realized (e.g. during the cache-buffer regrowth after a jump); that no longer loops by itself, but an item that invalidates its own layout when built (such as an asynchronous image load started in `fillContainer`) keeps the passes coming.
- **Settings About card: the app name and the copyright holder are localized through the hosting app's `App` table** — the card title looks up `productName` and the copyright line's `%@` looks up `groupName`, the same lookup the window title already used. Previously the title showed the raw `productName` and the copyright holder an untranslated `groupName`. A missing key still falls back to the identity string, so apps without those keys are unaffected; SampleApp's `App.xcstrings` gains a `SampleCompany` entry as the reference.
- **`SettingsExpander` with no items is not expandable** — the header is not clickable and shows no chevron; expandability follows `itemsSource` when it is assigned later. Needed because the About card's items now come from modules and may be empty.

### Added

- **`CascadeDatePicker.select(date:)` / `clearSelection()`**: programmatic selection of an arbitrary data-backed day (e.g. restoring a selection after a view rebuild) and programmatic clear (data aggregation untouched). Both fire `selectionChanged` like item clicks; clear carries `nil`.
- **`SettingsPanel.setGroup(_:visible:)`**: show or hide an appended group together with its header quick-jump button — the group body animates its height (expand/collapse matching `SettingsGroup`'s card-host rhythm: 333 ms EaseOut / 133 ms EaseIn) so following groups slide with the layout; the header button toggles instantly; repeated calls with the same value are no-ops, unknown groups are silently ignored. The `append(glyph:title:cards:)` convenience overload now returns the created `SettingsGroup` (`@discardableResult`), so callers of either append overload hold the group reference `setGroup` needs.
- **`TimeSpan.make(milliseconds:)` / `WinUI.Duration.make(milliseconds:)`** (`Support/Duration+Extensions.swift`): the single site for the ms → 100ns-tick conversion behind every animation duration — replaces the three per-control private `makeDuration` copies (`PageTransitionHost` / `SettingsExpander` / `SettingsPanel`) and the inline `* 10_000` constructions (`ChevronIcon`, `AnnotatedScrollBar`, the `BrushTransition` setups in `SettingsCard` / `SettingsExpander`, `FadeSlideItemTransitionProvider`'s init defaults; default values unchanged).
- Sample page **"Image Toggle Buttons"** (`rs://sample/image-toggle-buttons`): standard `WinUI.ToggleButton` carrying PNG images as `content` (image-only and image+caption composed forms, independent toggles with a checked readout — state observed via `click`, since the projection exposes no `checked`/`unchecked` events on `ToggleButton`), `AppBarToggleButton` with the same PNGs in the icon slot (`ImageIcon` full-color vs `BitmapIcon` `showAsMonochrome` recolor), and a sprite-sheet card of 15 cell-icon `ToggleButton`s (`VariableSizedWrapGrid`, list-item form: icon over a random color bar, name + randomly drawn IF-staining/marker lines right, right-click MenuFlyout re-rolls a row's picks) alongside multi-select collection comparison cards over the same rows: a native `GridView` (`SelectionMode = Multiple`, uniform `ItemsWrapGrid` expanding to full height, reads via `selectedRanges`) and an `RsUI.ItemsView` (`selectionMode = .multiple`, reads via `selectedIds`); the official ItemsView sample page's selection-mode group gains a `Multiple` option. Six 20px shape PNGs and 15 cell-icon PNGs at natural source resolution (~200–280 px, sliced from a labeled illustration — border-flood background removal, content trim, square pad) ship in `Samples/Assets`, resolved from the resource bundle as `file:///` URIs.
- **`ImageCarousel`** (`Controls/ImageCarousel.swift`): a vertical-only image carousel that is just `ScrollView` + `ItemsRepeater` + `PipsPager`. Scrolling, inertia and snapping are all `ScrollView`'s own — mouse wheel and touch are left to it, with one native `ScrollSnapPoint` per page so a scroll comes to rest with a page centered. The control loads images by URL (`http(s)` and `file` URIs; a busy ring while loading, an error glyph on failure, sources cached per URL), keeps the slide nearest the viewport center full size while the others scale down with their distance (one Composition `ExpressionAnimation` per slide, evaluated on the composition thread — the WinUI Gallery "Animated Scrolling and Content Display" look), centers a slide on tap and keeps the pager in sync with the current page. Public surface: `init(imageURLs:)`, `setImageURLs(_:)`, `selectedIndex`, `selectedIndexChanged`, `slideHeight` (slides stretch to the viewport width; slide height vs. control height decides how many slides share the screen), `spacing`, `neighborScale`, `minimumScale`, `pipsPager`. Element anchoring is switched off inside the control (with the default on, a window transition left the reported scroll offset a whole page away from the visual position). Requires swift-winui at or after `70a08c4` (the `ScrollSnapPoint` / `RepeatedScrollSnapPoint` projections). The host must constrain the control in both dimensions.
- Sample page **"Image Carousel"** (`rs://sample/image-carousel`): the remote-URL carousel (picsum.photos, with one missing file showing the failure state) with Previous / Next, reload and clear buttons and a `NumberBox` that changes the slide height live; a local-file carousel with a neighbor-scale slider.

### Fixed

- All WinUI-subclassed framework classes (24) and the GUI test-host windows (6) restate the inherited `@unchecked Sendable` conformance, clearing every Swift 6 "must restate inherited '@unchecked Sendable' conformance" warning. Downstream apps hit the same warning on their own UI subclasses (class Sendable is never implicit, even `final` without stored properties) — restate `@unchecked Sendable` on each, see the convention note in AGENTS.md (Toolchain Version Note).
- The `RsUITests` and `PageControlTests` mock pages conform to the current `Page` protocol again (`view` slot, optional `content`); `swift build` and `swift test` had failed since the protocol change.
- `NavigationView.selectItem(with:)` expands the ancestors of a nested item and lays out before selecting it — WinUI does not expand a parent group when one of its children is selected programmatically, and the child's container only exists once that expansion has been laid out; without both steps the selection indicator was missing after restoring a nested page (or selecting it from a search result). The item lookup now returns the path from the top level; `selectFirstItem()` and `firstItemURL` behave as before.
- **The built-in Settings page shows current state after Back/Forward** — `SettingsPage` no longer caches its view: `view` stays `nil` and the page is rebuilt through `content` (hence through every module's settings group) each time it is displayed. Previously the cached view came back unchanged, so controls built from preferences kept stale state (a button left disabled although the data it reflects had changed, for instance). Expander state and scroll position are therefore not preserved across navigations.

## [0.1.0] — 2026-09-21

First tagged version. Changes below are summarized from the `main` history before this tag (the full-review refactor batches); "Breaking" entries are relative to earlier `main` commits that downstream projects may still target.

### Breaking

- **`SettingsGroup.expand` renamed to `isExpandedChanged`** (matches the `pageChanged` / `valueChanged` past-tense convention; fires with the new `isExpanded` value after a user toggle).
- **`NavigationViewWindow.init(_ forceMinimalMode:)` gained a parameter label**: `init(forceMinimalMode: Bool = false)`. Positional callers must switch to the labeled form.
- **`SettingsExpander` has a single data source**: the init `items:` parameter now writes directly into the public `itemsSource` property (initialization does not trigger `didSet`). Assigning `itemsSource = nil` no longer falls back to init-provided items — it means "no items".
- `WindowContextHost.hwnd` is now `WindowId?` (internal protocol): `MainWindow` returns `appWindow?.id`, so `WindowContext.pickFolder` / `pickSaveFile` become a silent no-op after the host window closes instead of trapping on the nil IUO.

### Behavior changes

- `PageTabView`: closing the last remaining tab now rebinds the shared `PageFrame` to an empty `PageModel` and fires `pageChanged(nil)`, letting the host reopen the first nav item. Previously the closed page stayed rendered with the strip hidden and no way back.
- `PageControl.navigate(to pages:) -> Int` (both conformances) now returns **the number of pages actually opened**; previously `PageTabView` returned the total tab count.
- `AppInstance.redirectOrRegister`: the second instance now waits for the activation redirect to complete (5s timeout guard) before `exit(0)` — fixes the flaky "second launch doesn't focus the running window".
- Fullscreen round-trips save and restore `extendsContentIntoTitleBar` (previously hardcoded back to `true`, corrupting caption layout on windows that never used `useMicaBackdrop()`).
- `SettingsCard` / `SettingsExpander` refresh their Fluent token brushes on `actualThemeChanged` (previously stale until the next pointer state change).
- `SettingsExpander` / `SettingsGroup` / `ChevronIcon` coalesce expand/collapse requests that arrive mid-animation instead of dropping them (`pendingExpanded` replay; chevron continues from the current angle).
- `RangeSlider.snapped(_:)` anchors its step grid at `minimum`, matching `settleToStep()` — values no longer jump on release when `minimum != 0`.
- `exitFullscreen` force-resets local state (with a warning log) if the fullscreen state ever diverges, instead of staying stuck.
- `App.onLaunched` no longer has a `--new-window` flag helper; launches with `--new-window` (e.g. the JumpList entry) reach the primary instance through single-instance redirection → `onActivated` opens the new window.

### Added

- `EventHandler` / `EventWithArgumentHandler`: `addHandler` returns an `EventHandlerToken`, and `removeHandler(_:)` unregisters.
- All five `startObserving(_:onChanged:)` mirrors (`Page`, `NavigationViewItem`, `ProgressBar`, `ProgressRing`, `Window`) return a cancellable `Task<Void, Never>` and share one implementation (`Support/StartObserving.swift`).
- `fluentThemeBrush(_:)` shared Fluent token brush lookup (`Support/Brush+Extensions.swift`).
- Automation names for icon-only controls: shell Back/Forward, tab-strip "close others", `SettingsGroup` expand toggle, `SettingsPage` theme/language combos; `NavigationViewItemWithAction` label gets `textTrimming`.
- `AppearancePage` MVVM reference implementation (`@Observable` view model + observation-driven UI + cancel-on-rebuild).
- Unit test suites: `PageModelTests`, `RangeSliderStateTests` (minimum-anchored snap), `GridViewSelectionModelTests`, `ModelsTests` (AppTheme / AppLanguage / AppRoute). 39 tests total.
- Sample helpers: `makeClickableCard`, `makeCaption`, `makeSectionTitle/Subtitle`, `sampleModuleID` single source for module routes; sample captions use `TextFillColorSecondary/TertiaryBrush` instead of hardcoded grays.

### Fixed

- `PageTabView.navigate(to: [])` no longer traps (bounds guard + `as?` instead of `as!`).
- `SettingsCard` description is built as a plain `TextBlock` — text containing `&` / `<` / `>` no longer crashes `XamlReader`.
- `SettingsPage` combo `selectedIndex == -1` (deselect events) no longer crashes / flips the theme.
- `Viewer` splitter drag handlers no longer retain the splitter (self-reference cycle); `setPaneLengthRange` logs on unsupported edges.
- `AppBarButton.makeIconOnly` XML-escapes the glyph substitution.
- `AppContext.iconAppxUri` returns `nil` with a warning when the icon is not under the package root (no malformed `ms-appx://` URI); `openNewWindow` logs activation failures instead of swallowing them.
- `AppRoute.maxHistoryPages` is clamped to a minimum of 1 (runtime `didSet` + after-preferences-load guard).
- Numerous `(try? …) as!` force casts replaced with guarded fallbacks across samples and GUI test hosts.

### Known limitations

- `AppTheme.auto` always resolves to dark; real system-theme following needs `UISettings` projected into swift-uwp (TODO in code).
- Native tab tear-out remains disabled (`CanTearOutTabs="False"`, see the two linked microsoft-ui-xaml issues in `PageTabView`).
- GridView marquee selection re-syncs at O(n) per pointer-move frame; fine for small lists, unmeasured for large ones.
- `PageControl` is internal; hosts outside the RsUI module cannot drive `PageFrame` / `PageTabView` polymorphically.
