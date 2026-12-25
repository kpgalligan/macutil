# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Cut and Run is a macOS 14+ menu bar launcher (Raycast-style): app/file/command search, calculator, clipboard history, snippets, window management and Ask AI. Swift 6 language mode, AppKit shell with SwiftUI content.

The app was called Macey. In anything a person reads, write "Cut and Run", never "Cut & Run". The `MaceyKit`/`MaceyCore` modules, `macey.*` command IDs (saved in usage history and hotkey settings) and the Keychain service `dev.macey.Macey` keep the old name on purpose: changing the last two orphans users' data. `AppSupport` migrates files and settings from Macey builds.

## Commands

```sh
swift build                                                    # libraries only, not the app
swift test                                                     # all tests (Swift Testing, not XCTest)
swift test --filter MaceyCoreTests                             # one target
swift test --filter MaceyKitTests.LauncherModelTests/escapeOrder   # one test

# The app itself: CutAndRun.xcodeproj is gitignored and generated from project.yml
xcodegen generate
xcodebuild -project CutAndRun.xcodeproj -scheme CutAndRun -configuration Debug -derivedDataPath build build
open "build/Build/Products/Debug/Cut and Run.app"
```

Change app target settings and Info.plist keys in `project.yml`, never in the generated project. No linter or formatter is configured.

## Architecture

- `Sources/MaceyCore`: pure value types and logic (search ranking, calculator, layout geometry, clipboard/snippet models). Imports only Foundation/CoreGraphics; no AppKit, no I/O beyond the app directory scan.
- `Sources/MaceyKit`: `@MainActor @Observable` screen models, system services, persistence and SwiftUI views.
- `App/main.swift`: only starts `AppDelegate`, which is the composition root. All services are constructed and injected there.

### Screens and actions

`LauncherModel` owns a stack of `ScreenModel`s with `RootScreenModel` always at the bottom. Screens expose `SearchResult`s, whose `ResultAction`s carry an `ActionEffect` describing what to do. `LauncherModel.perform` dispatches on the effect:

- `.pushScreen` goes to the `makeScreen` closure supplied by `AppDelegate`.
- `.screenCommand` / `.dismissingCommand` go to the top screen's `perform(command:)` (the latter then hides the panel). Neither records usage.
- Everything else goes to `ActionPerforming` (`SystemActionPerformer`), records usage (which boosts ranking) and dismisses.

Adding a screen touches: `ScreenID` (`Models.swift`), a `CommandDescriptor` in `CommandCatalog.all`, the `makeScreen` switch in `AppDelegate`, and the `as?` chain in `LauncherRootView.screenBody`. A missing case in the last two fails silently (no push, or an empty body). Screens with their own text fields also need handling in `Views/SearchField.swift`.

`PanelController` hosts the SwiftUI root in a non-activating `NSPanel`, resizes it to the height the view reports, and hides it on losing key focus. Hiding or re-showing pops to the root and calls `teardown()` on removed screens.

### System integration

- Because the panel is non-activating, paste, snippet and layout actions target `FrontAppTracker.current`, the last active app other than Cut and Run.
- Cut and Run must ignore its own side effects: pasteboard writes carry `SystemClipboard.ownWriteType` so clipboard history skips them, and posted key events carry `SystemPaster.syntheticEventTag` so `SnippetExpander` treats them as word boundaries. Any new pasteboard write or synthetic event needs the same marker.
- Copies marked concealed, transient or auto-generated are never recorded.
- Clipboard history, snippet expansion and layout hotkeys are all off by default. While clipboard history is off, pasteboard contents are not read.
- `AccessibilityPermission.isGranted` never prompts; `request()` does, so call it only in response to a user action.
- Window rects use Accessibility coordinates (top-left origin); convert `NSScreen` frames with `WindowGeometry.flipped`.
- Switch Windows lists and controls other apps' windows through `WindowListing`, implemented by `SystemWindowAccess`. `AXUIElementSetMessagingTimeout` applies only to the exact element object it is called on, so set it on every element before messaging it, and never change the process-wide timeout.
- The gap and size cycling for tiled windows (`WindowSettings`, passed to `WindowManager` as `WindowTiling`) are both off by default. With the defaults, layouts keep their original frames.
- Saved window layouts are captured and restored by `WindowArranger`. A restore only moves and resizes windows that are already open; it launches, closes, raises and focuses nothing, and bypasses `WindowManager`. Window handles leave `openWindows()` with the 1 s action timeout already set.
- Global hotkeys are Carbon registrations that live as long as the returned object. `HotKeySettings` rejects conflicts with other actions and with the fixed layout bindings in `WindowHotKeys`.

### Ask AI

`SlaudeAIService` streams through the `Anthropic` product of the `Slaude` package, pinned by revision because it has no tags. It is the only source file that imports `Anthropic`; everything else uses the `AIStreaming` protocol and `AIRequest`/`AIError` types. The API key comes only from the Keychain (`KeychainAPIKeyStore`), never the environment. Selectable models are in `AIModelCatalog` (`MaceyCore/AskAI.swift`).

### Persistence

JSON files under `~/Library/Application Support/Cut and Run/` (usage, clipboard history plus images, snippets, saved window layouts); toggles, hotkeys and the chosen model in `UserDefaults`.

## Tests

System access sits behind protocols or injected closures (`FileSearching`, `ClipboardAccess`, `WindowAccessing`, `KeystrokeMonitoring`, the hotkey `register` closure, ...) with stubs in `Tests/MaceyKitTests`. Stores and models default to the real Application Support paths and `UserDefaults.standard`, so tests must pass a temp URL and a unique `UserDefaults(suiteName:)`.
