# Cut and Run vs. Raycast for Mac

**Feature review · 24 December 2026** · Cut and Run `0ca6593` · [Raycast for macOS v2.18](https://www.raycast.com/changelog/macos/2-18)

Cut and Run already covers the basic keyboard workflow of finding an app, choosing an action, retrieving copied text, inserting a snippet and moving a window. **The biggest everyday gap is control over what the launcher finds and does.** You can give Search Files a shortcut, but you cannot give one to your editor, pin a project folder or turn a frequent website search into a command.

The largest structural gap is [extensions](https://manual.raycast.com/extensions). Raycast users can add service integrations or run [scripts](https://manual.raycast.com/script-commands) without waiting for a release. Cut and Run ships a fixed catalog. Building a small script runner would address personal automation, while compatibility with the [Raycast Store](https://www.raycast.com/store) would require a separate platform decision.

**124 workflows reviewed** · 12 present · 33 partial · 79 missing. These counts describe the rows below. A shortcut and a whole subsystem can each take one row, so the totals cannot measure percentage parity.

## Where to start

My suggested order assumes the goal is a personal Mac launcher. It favors frequent tasks, useful privacy controls and changes that benefit multiple commands. The **★** marks 25 rows worth reviewing first. The examples below describe desired outcomes for a future version.

| Order | Decision | A concrete test of the result |
|---|---|---|
| 1 | [Personalize search](#search-and-ranking) and [shortcuts](#actions-and-shortcuts) | Assign `ed` and a hotkey to an editor. Pin it above suggestions. Make web search the first unmatched action. Reopen the app and verify all three choices. |
| 2 | [Open destinations](#urls-and-quicklinks) | Paste a domain and open it directly. Define a site search and run `docs A&B` as one correctly encoded search term. Let it work without any AI setup. |
| 3 | [Protect clipboard data](#clipboard-history) and [bring snippets over](#snippets-and-placeholders) | Exclude one app, expire unpinned copies after a day, save a clip as a snippet and import a library with a duplicate keyword. Preview unresolved placeholders before saving. |
| 4 | [Improve file actions](#files-and-screenshots) and [app control](#applications-and-navigation) | Open `~/Downloads`, preview a match without leaving the launcher and search ⌘K for Reveal. Offer Quit only for a running app. |
| 5 | [Extend local calculations](#calculator-and-instant-answers) and [system actions](#system-and-personal-tools) | Return `36` for `15% of 240`, handle unit and time-zone conversions, and expose Lock Screen as a bindable command. |
| 6 | [Decide the automation boundary](#extensions-and-automation) | Try one user-chosen script directory, one input and a visible result or error. Decide separately whether third-party UI, an SDK and distribution justify their cost. |

**Defaults worth preserving**

Recording clipboard history, expanding keywords and enabling the default window shortcuts are opt-in. Individual custom window hotkeys work independently of that last toggle. Ask AI uses a personal Anthropic key and needs no launcher subscription. The provider can charge for requests.

## How to read the comparison

- **Present** means the named task has a working path in code. **Partial** means part of that task exists with the listed limits. **Missing** means no equivalent built-in path was found. Merely launching another app or writing a general AI prompt does not count as an integration.
- **Core** covers ordinary Mac functionality, including public extensions. **Pro** denotes a documented paid Raycast feature. **Mixed** groups free and paid behavior. **Org** covers team and enterprise features. These labels describe the main Raycast workflow. Individual subcommands can have different requirements. See the [plan comparison](https://www.raycast.com/pricing) and [billing guide](https://manual.raycast.com/billing).
- The benchmark is the [Raycast Launcher Manual](https://manual.raycast.com/), [v2 changes](https://manual.raycast.com/new-in-v2) and [Mac release notes](https://www.raycast.com/changelog/macos). The manual covers multiple platforms. Windows [Run](https://manual.raycast.com/run), [Games](https://manual.raycast.com/games), mobile features and platform-specific system commands without clear Mac support are excluded. The [Agents app](https://manual.raycast.com/agents) is a [separate Mac download](https://www.raycast.com/changelog/macos/2-18). The review samples integrations to show what the extension platform enables. The Store maintains the full catalog.
- **Source conflict.** The billing guide still mentions five free notes. The [Mac v2.10 change](https://www.raycast.com/changelog/macos/2-10) and [Notes FAQ](https://www.raycast.com/core-features/notes) explicitly say unlimited. This review follows those feature-specific sources.
- **Verification.** I traced the [catalog](../Sources/MaceyCore/CommandCatalog.swift), [service wiring](../Sources/MaceyKit/AppDelegate.swift), [screen routing](../Sources/MaceyKit/Views/LauncherRootView.swift), [dispatch](../Sources/MaceyKit/LauncherModel.swift), [settings](../Sources/MaceyKit/Views/SettingsView.swift) and related tests. The 24 catalog entries comprise 17 window actions, five screen commands, Settings and one fallback-only web search. Calculator and indexed apps are separate. `swift test` passed all 291 tests in 26 suites. This is a source and documentation review. It does not establish live behavior with real permissions, model accounts, Spotlight indexes or multiple displays.

## Review by area

| Area | Present | Partial | Missing |
|---|---:|---:|---:|
| [Search and ranking](#search-and-ranking) | 1 | 3 | 4 |
| [Actions and shortcuts](#actions-and-shortcuts) | 2 | 5 | 2 |
| [Applications and navigation](#applications-and-navigation) | 1 | 1 | 6 |
| [Files and screenshots](#files-and-screenshots) | 1 | 3 | 4 |
| [URLs and Quicklinks](#urls-and-quicklinks) | 0 | 1 | 3 |
| [Calculator and instant answers](#calculator-and-instant-answers) | 1 | 1 | 7 |
| [Clipboard history](#clipboard-history) | 1 | 6 | 4 |
| [Snippets and placeholders](#snippets-and-placeholders) | 2 | 4 | 3 |
| [Window management](#window-management) | 2 | 1 | 5 |
| [System and personal tools](#system-and-personal-tools) | 0 | 0 | 6 |
| [Writing, notes and focus](#writing-notes-and-focus) | 0 | 0 | 7 |
| [Extensions and automation](#extensions-and-automation) | 0 | 0 | 6 |
| [Quick AI and conversations](#quick-ai-and-conversations) | 1 | 2 | 5 |
| [AI providers and cost controls](#ai-providers-and-cost-controls) | 0 | 2 | 2 |
| [AI tools and reusable workflows](#ai-tools-and-reusable-workflows) | 0 | 0 | 7 |
| [Preferences and maintenance](#preferences-and-maintenance) | 0 | 4 | 3 |
| [Backup, sync and organizations](#backup-sync-and-organizations) | 0 | 0 | 5 |
| **All workflows** | **12** | **33** | **79** |

## Search and ranking

**Raycast** · [Search bar](https://manual.raycast.com/search-bar) · [Settings](https://manual.raycast.com/settings) · [Keyboard shortcuts](https://manual.raycast.com/keyboard-shortcuts)

**Cut and Run** · [RootSearch](../Sources/MaceyCore/RootSearch.swift) · [FuzzyMatcher](../Sources/MaceyCore/FuzzyMatcher.swift) · [UsageHistory](../Sources/MaceyCore/UsageHistory.swift) · [RootScreenModel](../Sources/MaceyKit/RootScreenModel.swift) · [LauncherModel](../Sources/MaceyKit/LauncherModel.swift) · [RootSearchTests](../Tests/MaceyCoreTests/RootSearchTests.swift) · [RootScreenModelTests](../Tests/MaceyKitTests/RootScreenModelTests.swift) · [CommandCatalog](../Sources/MaceyCore/CommandCatalog.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Open and search | Present | Core | Invoke the launcher anywhere and fuzzy-match installed apps and commands. | ⌥Space by default. Searches ignore case and accents, favor exact names and prefixes, and recognize initials and scattered letters. |
| ★ Learn which result I mean | Partial | Core | Learn choices for each query, including matches on keywords and subtitles. Adjust sensitivity and reset a result’s ranking. | Scores use titles and a global count and recency boost by result ID. Opening a screen records no use. Choosing Show in Finder can boost an app. There is no per-query learning, reset or sensitivity setting. |
| Start with an empty search | Partial | Core | Offer recent files, suggestions, pinned items and upcoming meetings when enabled. | Up to four recent apps, or alphabetical apps if none qualify, followed by five commands. Recent documents and events never enter this list. |
| ★ Pin and reorder favorites | Missing | Core | Keep chosen apps and commands at the top and change their order. | Suggestions change with usage. Only clipboard items can be pinned, within history. |
| Recall searches | Missing | Core | Cycle through earlier queries with the arrow keys and clear that history. | Up and down stop at the list boundaries. Usage records store IDs, dates and counts, with no query strings. |
| ★ Choose fallback commands | Partial | Core | Pick and reorder destinations for unmatched text, including commands that take arguments. | Fixed order of Ask AI, Search Files and Google. All three appear only when no listed command or app matches, even if there are file hits. No way to prefer web search over AI. |
| Choose search sources | Missing | Core | Include or remove files and contacts, disable individual commands or hide apps. | The catalog determines visibility. Turning off clipboard recording still leaves the command searchable. |
| Enter command arguments | Missing | Core | Collect up to three inline values, including text, passwords and menu choices. | A fallback can pass a single query into a screen or URL. No command declares input fields for root search. |

[Back to areas](#review-by-area)

## Actions and shortcuts

**Raycast** · [Action panel](https://manual.raycast.com/action-panel) · [Aliases and hotkeys](https://manual.raycast.com/command-aliases-and-hotkeys) · [Keyboard shortcuts](https://manual.raycast.com/keyboard-shortcuts) · [Hyper key](https://manual.raycast.com/hyper-key)

**Cut and Run** · [CommandCatalog](../Sources/MaceyCore/CommandCatalog.swift) · [HotKey](../Sources/MaceyCore/HotKey.swift) · [HotKeySettings](../Sources/MaceyKit/HotKeySettings.swift) · [SettingsModel](../Sources/MaceyKit/SettingsModel.swift) · [SearchField](../Sources/MaceyKit/Views/SearchField.swift) · [ActionsOverlay](../Sources/MaceyKit/Views/ActionsOverlay.swift) · [LauncherModel](../Sources/MaceyKit/LauncherModel.swift) · [SettingsTests](../Tests/MaceyKitTests/SettingsTests.swift) · [WindowLayout](../Sources/MaceyCore/WindowLayout.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Choose an action | Present | Core | Use Return for the first action, ⌘K for alternatives and Escape to go back. | The selected row supplies actions. Arrows or clicks select an action. The footer names available shortcuts. |
| ★ Search the action list | Partial | Core | Type to filter actions, drill into groups and configure an item inline. | The panel shows one flat list. Typing changes the underlying query and closes the list. Set Hotkey opens Settings. |
| Run secondary actions | Partial | Core | Use dedicated keys for secondary and tertiary actions, plus common operations such as copying a path. | ⌘Return is screen-specific, including Continue in Chat. App and file rows require ⌘K for Reveal. Snippet screens add ⌘N, ⌘E and ⌘S in context. |
| Move through long lists | Partial | Core | Jump by page or section and choose Emacs or Vim navigation. | Single-step selection and standard text-field behavior. No custom section jumps, page controls or navigation profiles. |
| ★ Assign aliases | Partial | Core | Set, change and remove app and command aliases. Prefixes help find commands and a space can start an argument. | Exact, case-insensitive built-in aliases only. Examples include `f`, `cb`, `sn`, `win`, `ai`, `set` and eight layouts. No alias editor or app aliases. |
| Record command hotkeys | Present | Core | Bind a global shortcut to a command, detect conflicts and clear the binding. | Launcher plus all 23 listed commands have recordable bindings. Conflicts can be reassigned with launcher protection. Labels follow the keyboard layout. |
| Discover useful bindings | Partial | Core | Suggest hotkeys based on use and let users adopt them together. | Defaults include ⌥Space and ⌃⌥V. There is an optional layout set and guidance for ⌘Space conflicts, without usage-based suggestions. |
| Use modifier gestures | Missing | Core | Bind a single left or right modifier, both sides together, a double tap or a modifier combination. | The recorder requires a named or printable key plus Command, Control or Option. Shift alone with a key does not qualify. |
| Remap a Hyper Key | Missing | Core | Turn Caps Lock, a modifier or function key into a modifier combination, with optional Shift and tap behavior. | No key remapping. A manually held multi-key chord still works. |

[Back to areas](#review-by-area)

## Applications and navigation

**Raycast** · [Applications](https://manual.raycast.com/applications) · [Search bar](https://manual.raycast.com/search-bar) · [Auto quit](https://manual.raycast.com/auto-quit) · [Navigation](https://manual.raycast.com/navigation)

**Cut and Run** · [AppIndexer](../Sources/MaceyCore/AppIndexer.swift) · [RootSearch](../Sources/MaceyCore/RootSearch.swift) · [SystemServices](../Sources/MaceyKit/SystemServices.swift) · [HotKey](../Sources/MaceyCore/HotKey.swift) · [AppDelegate](../Sources/MaceyKit/AppDelegate.swift) · [WindowManager](../Sources/MaceyKit/WindowManager.swift) · [AppIndexerTests](../Tests/MaceyCoreTests/AppIndexerTests.swift) · [PasteService](../Sources/MaceyKit/PasteService.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Launch and locate apps | Present | Core | Open an app, reveal its bundle and copy its path. | All three actions are available on app results through macOS workspace and clipboard services. |
| Find nonstandard apps | Partial | Core | Choose app folders, search deeper, use alternate names and Spotlight terms, and recognize aliases and mounted apps. | Rescans fixed Applications and CoreServices locations on show, following symlinks and one subfolder level. No user scopes, Finder alias resolution or metadata keyword search. |
| ★ Launch or hide one app by key | Missing | Core | Give an app a hotkey and choose always-show or toggle visibility. | Only the launcher and catalog commands can hold a hotkey. There is no binding for an installed app. |
| ★ Manage running apps | Missing | Core | Hide, quit, force quit or restart a selected app. | The result has the same three actions whether the app is running or closed. Quit in the menu only exits Cut and Run. |
| Inspect or remove apps | Missing | Core | Show Finder info or bundle contents, copy name or bundle ID, and uninstall apps. | Reveal and Copy Path are the nearest actions. No inspection or removal command. |
| Auto Quit | Missing | Core | Set an inactivity timeout per app, deferring quits during use, recording or supported playback. | Front-app tracking supports paste and layouts only. No idle rules or quit service. |
| Switch windows by title | Missing | Core | Find an open window by title or app, activate it, minimize, close or enter full screen. | Window Management lists positions. It cannot list windows or select a different document. |
| Search app menus | Missing | Core | Find and run enabled menu items in the foreground app, including nested actions. | Only Cut and Run’s own commands are searchable. No traversal of other apps’ menus. |

[Back to areas](#review-by-area)

## Files and screenshots

**Raycast** · [File search](https://manual.raycast.com/file-search) · [Search bar](https://manual.raycast.com/search-bar) · [Screenshots](https://manual.raycast.com/screenshots)

**Cut and Run** · [RootScreenModel](../Sources/MaceyKit/RootScreenModel.swift) · [FileSearchScreenModel](../Sources/MaceyKit/FileSearchScreenModel.swift) · [SystemServices](../Sources/MaceyKit/SystemServices.swift) · [RootSearch](../Sources/MaceyCore/RootSearch.swift) · [LauncherRootView](../Sources/MaceyKit/Views/LauncherRootView.swift) · [RootScreenModelTests](../Tests/MaceyKitTests/RootScreenModelTests.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Find by filename | Present | Core | Surface file and folder hits in root search and offer a dedicated Search Files command. | Both query Spotlight by filename from two characters, after 150 ms. Up to five inline hits follow apps and commands within the 50-row limit. Search Files allows 50 hits. |
| ★ Find recent files and inspect results | Partial | Core | Show recent files on empty input, metadata in Search Files and Quick Look previews. | Hits sort by last use and show an icon, name and parent path. Empty Search Files has no results, details pane or Quick Look. |
| ★ Navigate by path | Missing | Core | Open a typed path in Finder, browse folders, move up to the parent and sort by name or dates. | A slash is part of a filename query. A folder result opens externally. No in-panel directory navigation or path resolution. |
| Control indexing | Partial | Core | Select folders and volumes, skip ignored files and hidden items, exclude individual paths and rebuild the index. | Home-scoped Spotlight lookup excludes app bundles. No scope picker, ignore rules, hidden-file toggle, volume controls or index management. |
| Search inside documents | Missing | Core | Optionally use Spotlight content matches in addition to names. | The predicate tests the filesystem name only. A phrase unique to the document body cannot match. |
| ★ Act on a file | Partial | Mixed | Preview, duplicate, share, save a Quicklink or open a folder in Terminal. AI users can attach a file. | Open, Show in Finder and Copy Path work. No additional file operations or handoff to Ask AI. |
| Browse captures | Missing | Core | Find screenshots and recordings in a thumbnail grid. Filter by name, recognized text or date and paste the latest capture. | A saved screenshot can match by filename. There is no capture library, watched path, date filter or latest-screenshot action. |
| Recognize screenshot text | Missing | Core | Index image text on device, choose speed or accuracy, and copy extracted text. | The app can preview a copied image in history. It has no text recognition or screenshot index. |

[Back to areas](#review-by-area)

## URLs and Quicklinks

**Raycast** · [Search bar](https://manual.raycast.com/search-bar) · [Quicklinks](https://manual.raycast.com/quicklinks) · [Dynamic placeholders](https://manual.raycast.com/dynamic-placeholders)

**Cut and Run** · [CommandCatalog](../Sources/MaceyCore/CommandCatalog.swift) · [RootSearch](../Sources/MaceyCore/RootSearch.swift) · [SystemServices](../Sources/MaceyKit/SystemServices.swift) · [SnippetTemplate](../Sources/MaceyCore/SnippetTemplate.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| ★ Open a pasted URL | Missing | Core | Recognize full URLs and bare domains, infer HTTPS and suggest URL handlers. | There is no direct URL result. Choosing Search the Web sends the string to Google as a query, even if it is already a URL. |
| ★ Save destinations | Missing | Core | Name a URL, local path or app link, choose an opener, then launch it like a command. | No user-defined destination store. The ability to open a URL is internal to built-in actions. |
| ★ Search a chosen site | Partial | Core | Use a library or create a search URL with encoded input, clipboard text or selection. Run it by alias or hotkey. | Search the Web encodes one query into a fixed Google URL. It is fallback-only, with no dedicated binding or alternative engine. |
| Manage a link library | Missing | Core | Autofill from a tab or clipboard, organize with tags and icons, pin, hide, duplicate and import or export links. | There is no Quicklink editor or library. A snippet containing a URL only inserts text. |

[Back to areas](#review-by-area)

## Calculator and instant answers

**Raycast** · [Calculator](https://manual.raycast.com/calculator) · [Search bar](https://manual.raycast.com/search-bar) · [Settings](https://manual.raycast.com/settings)

**Cut and Run** · [Calculator](../Sources/MaceyCore/Calculator.swift) · [RootSearch](../Sources/MaceyCore/RootSearch.swift) · [CalculatorCard](../Sources/MaceyKit/Views/CalculatorCard.swift) · [CalculatorTests](../Tests/MaceyCoreTests/CalculatorTests.swift) · [LauncherModelTests](../Tests/MaceyKitTests/LauncherModelTests.swift) · [ClipboardHistory](../Sources/MaceyCore/ClipboardHistory.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Calculate and copy | Present | Core | Show a result while typing and copy it with Return. | Decimal arithmetic supports parentheses, unary minus and the four basic operators with precedence. For example, `(9 - 2) * 3` yields `21`. |
| Format calculations | Partial | Core | Use regional separators and highlighted expressions, with multiple copy formats. | The parser requires a binary operation and a finite result. It expects a decimal point and displays up to six fractional places. Only the formatted answer can be copied. |
| ★ Use percentages and functions | Missing | Core | Understand discounts, tips, powers, roots, trigonometry, rounding, fractions and number bases. | Inputs such as `15% of 240` and `sqrt(81)` leave the calculator and become ordinary searches. |
| ★ Convert measures | Missing | Core | Convert and combine physical, digital, design and rate units, including CSS sizing. | No unit parser. `8 km in miles` has no local answer. |
| Convert money | Missing | Core | Use exchange rates for currencies and crypto, with a refresh action and regional defaults. | No currency parser, rate source or refresh control. |
| ★ Work with dates and times | Missing | Core | Calculate relative dates, workdays and durations, compare cities and convert time zones or timestamps. | No temporal expressions. The date token in snippets only inserts today’s date. |
| Convert colors | Missing | Core | Preview color formats, change opacity, mix colors, read channels and check contrast. | The clipboard preview recognizes short and long RGB hex strings. Root search has no color result or converter. |
| Reuse answers | Missing | Core | Paste directly, continue from the answer, swap conversion units or browse three months of calculations. | Copy dismisses the launcher. Calculations are excluded from usage records and there is no separate history. |
| Look up live data | Missing | Core | Display weather, flight status, travel times and stock quotes, with controls for enabling each source. | No live cards or data providers. A Google search opens an external browser. |

[Back to areas](#review-by-area)

## Clipboard history

**Raycast** · [Clipboard history](https://manual.raycast.com/clipboard-history) · [Plans](https://www.raycast.com/pricing)

**Cut and Run** · [ClipboardHistory](../Sources/MaceyCore/ClipboardHistory.swift) · [ClipboardStore](../Sources/MaceyKit/ClipboardStore.swift) · [PasteboardWatcher](../Sources/MaceyKit/PasteboardWatcher.swift) · [ClipboardScreenModel](../Sources/MaceyKit/ClipboardScreenModel.swift) · [ClipboardView](../Sources/MaceyKit/Views/ClipboardView.swift) · [PasteService](../Sources/MaceyKit/PasteService.swift) · [ClipboardStoreTests](../Tests/MaceyKitTests/ClipboardStoreTests.swift) · [SnippetsScreenModel](../Sources/MaceyKit/SnippetsScreenModel.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Recall a copy | Present | Core | Search, preview, pin, copy, paste into the active app and delete individual entries. | Opt in first. The list groups pins and recent days, merges duplicates, previews contents and shows source and time. Paste uses Accessibility. Copy is available separately. |
| Filter by kind | Partial | Core | Distinguish text, emails, links, colors, images and files. | Search checks contents, source app and type. Tab cycles filters. Code is classified but grouped with text. Links require HTTP(S), colors require RGB hex and email has no filter. |
| Preserve copied formats | Partial | Core | Keep source representations together and pick a format when pasting, including rich text, HTML or plain text. | Stores one payload per change, prioritizing file paths, then plain text, then a PNG conversion. Multiple file paths stay together. Text over 100,000 characters and PNGs over 10 MB are skipped. |
| ★ Exclude sensitive apps | Partial | Core | Choose apps whose copies never enter history, including password utilities. | The watcher ignores concealed, transient, generated and self-marked copies. There is no app exclusion list. An unmarked value from a sensitive app can still be recorded. |
| ★ Limit retention | Partial | Mixed | Free offers periods from one day through three months. Pro adds six months, a year and unlimited retention. | The store trims to 200 unpinned entries on insert, independently of age. Turning history off stops capture and retains existing JSON and PNG files. A low-volume user can retain a copy indefinitely. |
| Clear a time range | Partial | Core | Delete entries from a recent interval or clear the entire history. | Delete one entry or clear unpinned history. No timed deletion or single action to remove every pin as well. |
| Control pasting and recency | Partial | Core | Choose paste or copy as primary, prefer plain text and optionally promote reused entries. | The target and permission state determine the first action. Reusing an item does not move it to the top. |
| ★ Reuse a clip as a snippet | Missing | Core | Edit or rename entries, share them or turn frequently used text into a snippet. | The libraries are separate. It takes a copy, a trip to Search Snippets, a new snippet and a paste. No rename, edit or share action. |
| Search and extract image contents | Missing | Core | Search by recognized words, copy text from an image or decode a QR code. | Image previews show pixels and dimensions. Text inside the image cannot match. |
| Paste sequentially | Missing | Core | Walk backward through copies with repeated invocations, optional line breaks and a timeout or manual reset. | Every invocation requires choosing an entry. |
| Manage remote copies and previews | Missing | Core | Choose whether to capture Universal Clipboard items immediately and fetch visual previews for links. | Only local pasteboard changes are observed. No cross-device capture policy or link cards. |

[Back to areas](#review-by-area)

## Snippets and placeholders

**Raycast** · [Snippets](https://manual.raycast.com/snippets) · [Dynamic placeholders](https://manual.raycast.com/dynamic-placeholders) · [Import and export](https://manual.raycast.com/import-export)

**Cut and Run** · [Snippets](../Sources/MaceyCore/Snippets.swift) · [SnippetTemplate](../Sources/MaceyCore/SnippetTemplate.swift) · [SnippetStore](../Sources/MaceyKit/SnippetStore.swift) · [SnippetEditorModel](../Sources/MaceyKit/SnippetEditorModel.swift) · [SnippetsScreenModel](../Sources/MaceyKit/SnippetsScreenModel.swift) · [SnippetExpander](../Sources/MaceyKit/SnippetExpander.swift) · [SnippetInserter](../Sources/MaceyKit/SnippetInserter.swift) · [SnippetServicesTests](../Tests/MaceyKitTests/SnippetServicesTests.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Save and insert text | Present | Core | Create, edit, delete, search, copy and paste reusable text with an optional expansion keyword. | Search Snippets supports these operations, groups by folder and keeps an unfinished draft when the panel closes. ⌘N creates and ⌘E edits. |
| Find a template | Partial | Core | Match name, keyword or body. Assign multiple tags, filter by tag and pin common items. | Matches name, keyword or one folder. Text that occurs only inside the snippet body is invisible to search. No tags or pins. |
| Manage templates | Partial | Core | Start creation directly from root, duplicate a snippet, warn before deletion and select the primary action. | Creation starts inside the list. Delete is immediate. There is no duplicate command or default copy/paste preference. |
| Expand immediately | Present | Core | Replace a typed trigger in the foreground app, with a global off switch. | Opt-in Accessibility monitoring expands the longest matching suffix. Triggers are case-sensitive, 2–32 characters without spaces, with conflict checks. |
| ★ Control expansion boundaries | Partial | Core | Wait for a delimiter, keep or discard it, allow expansion inside words and exclude applications. | A matching suffix expands immediately, including within longer words. No word-only option, delimiter mode or per-app exclusion. |
| Tune expansion reliability | Missing | Core | Set insertion timing and clipboard response time, choose a completion cue and resolve macOS text replacement conflicts. | No user controls for timing or coordination with system replacements. |
| Insert dynamic values | Partial | Core | Use clipboard text, cursor, date, time, weekday, UUID, calculations, snippet references and historical clipboard entries where supported. | Only exact lowercase `{date}`, `{clipboard}` and `{cursor}` expand. The first cursor sets caret placement. Unsupported syntax stays literal. The clipboard token can read current text independently of history recording. |
| Prompt for values | Missing | Core | Reuse named arguments, defaults and dropdown choices. Format dates, apply offsets, or chain case and whitespace transformations. | No argument form or transformations. For example, `{argument name="client"}` would be pasted literally. |
| ★ Bring an existing library | Missing | Core | Import JSON or migrate from other expanders and macOS text replacements. Review conflicts and export snippets separately. | An internal JSON store exists, without an importer or exporter. A Raycast import record uses name, text and optional keyword. Cut and Run stores body, folder, ID and modification date as well. |

[Back to areas](#review-by-area)

## Window management

**Raycast** · [Window management](https://manual.raycast.com/window-management) · [Mac window commands](https://www.raycast.com/core-features/window-management) · [Navigation](https://manual.raycast.com/navigation) · [Plans](https://www.raycast.com/pricing)

**Cut and Run** · [WindowLayout](../Sources/MaceyCore/WindowLayout.swift) · [WindowManager](../Sources/MaceyKit/WindowManager.swift) · [WindowsScreenModel](../Sources/MaceyKit/WindowsScreenModel.swift) · [WindowsView](../Sources/MaceyKit/Views/WindowsView.swift) · [HotKeySettings](../Sources/MaceyKit/HotKeySettings.swift) · [WindowLayoutTests](../Tests/MaceyCoreTests/WindowLayoutTests.swift) · [WindowManagerTests](../Tests/MaceyKitTests/WindowManagerTests.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Tile the focused window | Present | Core | Snap to halves, corner quarters, thirds or two-thirds. Maximize, center and restore. | 17 commands in all. Four halves, four quarters, five third-based regions, Maximize, Center, Next Display and Restore. Search, previews and individual hotkeys are wired. The default key set is opt-in. |
| Undo the last placement | Present | Core | Restore prior size and position. | Keeps one previous frame per window for up to 50 windows in memory. Restore consumes the saved frame. |
| Move across displays | Partial | Core | Move in either direction between monitors and between adjoining macOS Spaces. | Next Display wraps in screen order and scales the window proportionally. No reverse or Space command. |
| Use more placements | Missing | Core | Maximize one axis, move to an edge, toggle native full screen, use fourths or sixths, or type a size or position. | Maximize fills the usable display area. There is no native full-screen toggle, partial maximize or numeric input. |
| Adjust tiling behavior | Missing | Core | Set screen and window gaps, cycle sizes on repeat, leave room for Stage Manager and choose shortcut presets. | Fixed fractions of the visible frame. Repeating a layout targets the same rectangle. |
| Choose a grid region | Missing | Core | Draw a region on an overlay and restore the window later. | Previews illustrate predefined rectangles without interactive region selection. |
| Define a placement | Missing | Pro | Create, duplicate and invoke named commands with absolute or relative dimensions and offsets, including via deeplink. | Positions are compiled into an enum. Users can change hotkeys but cannot define a new position. |
| Restore a workspace | Missing | Pro | Capture a current layout or arrange several apps per display, with launch arguments and rules for other windows. | Only the previously focused window is changed. No capture, app launching as part of a layout, or saved multi-window configuration. |

[Back to areas](#review-by-area)

## System and personal tools

**Raycast** · [System commands](https://manual.raycast.com/system-commands) · [Mac system actions](https://www.raycast.com/core-features/system) · [Search bar](https://manual.raycast.com/search-bar) · [Calendar](https://manual.raycast.com/calendar) · [Navigation](https://manual.raycast.com/navigation)

**Cut and Run** · [CommandCatalog](../Sources/MaceyCore/CommandCatalog.swift) · [AppDelegate](../Sources/MaceyKit/AppDelegate.swift) · [SystemServices](../Sources/MaceyKit/SystemServices.swift) · [Models](../Sources/MaceyCore/Models.swift) · [SettingsView](../Sources/MaceyKit/Views/SettingsView.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| ★ Run Mac system commands | Missing | Core | Lock, sleep, restart, log out, shut down or sleep displays. Adjust volume, mute, change appearance or show the desktop. | There is no system command group. A launcher hotkey only triggers an existing command. |
| Manage Finder and apps in bulk | Missing | Core | Toggle hidden files, open or empty Trash, eject disks, hide others, unhide or quit several apps with exceptions. | Show in Finder selects a path. The app does not manage disks, Trash, Finder preferences or groups of processes. |
| Open a settings pane | Missing | Core | Search for a specific System Settings destination or Raycast preference by name. | The Settings command opens Cut and Run. Shortcut setup links to Keyboard settings, with no searchable pane catalog. |
| Search and create contacts | Missing | Core | Find Apple Contacts, copy fields, open a record or create one with labeled phone numbers, addresses and emails. | No contact source, editor or contact actions. |
| Check and manage a calendar | Missing | Core | Search events, choose calendars, create events, respond to invites, block time, contact attendees and copy availability. | No Calendar integration. Launching the Calendar app is the only general workaround. |
| Join meetings | Missing | Core | Surface the next call in root search or the menu bar. Join manually or automatically, with optional confirmation, camera preview and Granola transcription. | No agenda, conference-link detection, timed join or meeting integration. |

[Back to areas](#review-by-area)

## Writing, notes and focus

**Raycast** · [Mac releases](https://www.raycast.com/changelog/macos) · [Emoji and symbols](https://manual.raycast.com/emoji-symbols) · [Translate](https://manual.raycast.com/translate) · [Mac v2.17](https://www.raycast.com/changelog/macos/2-17) · [Notes](https://manual.raycast.com/notes) · [Mac v2.10](https://www.raycast.com/changelog/macos/2-10) · [Notes FAQ](https://www.raycast.com/core-features/notes) · [Focus](https://manual.raycast.com/focus)

**Cut and Run** · [CommandCatalog](../Sources/MaceyCore/CommandCatalog.swift) · [RootSearch](../Sources/MaceyCore/RootSearch.swift) · [SnippetsScreenModel](../Sources/MaceyKit/SnippetsScreenModel.swift) · [AskAIScreenModel](../Sources/MaceyKit/AskAIScreenModel.swift) · [AppDelegate](../Sources/MaceyKit/AppDelegate.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Pick emoji and symbols | Missing | Core | Search Unicode names, categories and custom keywords. Pin, choose skin tones, copy or paste. Use colon completion in Raycast fields. | A snippet can contain an emoji, but there is no picker, symbol index, autocomplete or system picker replacement. |
| Define a word | Missing | Core | Look up typed or selected text with Define Word, documented in the Mac release notes. | No dictionary command or selection lookup. |
| Translate | Missing | Pro | Detect languages, translate inline or in a dedicated split view, swap languages and paste back. Create custom pairs and start from selected text. | A user can ask Claude manually. There is no automatic translation result, language picker or selection workflow. |
| Capture and edit notes | Missing | Core | Create a daily or standalone note, format headings and tasks, insert images, collapse sections and navigate between notes. | Snippet editing serves reusable text. No floating document editor, task mode or daily note command. |
| Organize and recover notes | Missing | Mixed | Search, pin and revisit notes. Restore deleted notes within 60 days. Pro adds sync and deleted-note previews. | No notes library, trash, restore action or attached-note context for AI. |
| Block distractions | Missing | Core | Start a timed or open-ended session with a goal, block or allow apps and sites, reuse categories, pause for breaks and restore apps. | No session timer, website rules or app blocking. |
| Integrate focus sessions | Missing | Core | Track progress in the menu bar, reuse a session, invoke Apple Shortcuts actions or control it with deeplinks. | No focus state, Shortcuts actions or incoming session links. |

[Back to areas](#review-by-area)

## Extensions and automation

**Raycast** · [Extensions](https://manual.raycast.com/extensions) · [Store](https://www.raycast.com/store) · [Extension API](https://developers.raycast.com/) · [Script commands](https://manual.raycast.com/script-commands) · [Deeplinks](https://developers.raycast.com/information/lifecycle/deeplinks) · [Widgets](https://manual.raycast.com/widgets) · [Plans](https://www.raycast.com/pricing)

**Cut and Run** · [CommandCatalog](../Sources/MaceyCore/CommandCatalog.swift) · [Models](../Sources/MaceyCore/Models.swift) · [AppDelegate](../Sources/MaceyKit/AppDelegate.swift) · [LauncherRootView](../Sources/MaceyKit/Views/LauncherRootView.swift) · [SystemServices](../Sources/MaceyKit/SystemServices.swift) · [project.yml](../project.yml)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Install extensions | Missing | Core | Browse compatible public or private extensions, install and configure them, disable commands, update or uninstall. | The set of commands and screens ships with the app. There is no discovery, installation or update mechanism. |
| Use third-party services | Missing | Core | Store examples include Chrome tabs and bookmarks, Linear issues, Slack messages, VS Code projects, 1Password and a screen color picker. | Opening an installed app is possible. No corresponding integration commands or runtime to load them. These are examples of one platform gap. |
| Build and distribute extensions | Missing | Core | Develop with React, TypeScript and Node, use host UI and APIs, test locally and publish to the Store. | New commands require Swift changes and a rebuild. The internal screen and effect types are not an external API. |
| ★ Run script commands | Missing | Core | Create or index scripts from selected directories, expose metadata, arguments and output modes, bind shortcuts and route fallback text to scripts. | No script discovery, metadata parser, interpreter invocation or output presentation. Opening a script file delegates to its default app. |
| Invoke commands from other apps | Missing | Core | Copy command deeplinks and open them from scripts or other apps, passing supported arguments. | Can open external URLs. No registered incoming URL scheme or command router in the app target. |
| Build a widget row | Missing | Core | Add, resize, reorder and interact with weather, agenda, media, notes, AI usage or extension widgets above empty search. | The empty view has two static section types. No widget host, background refresh or widget actions. |

[Back to areas](#review-by-area)

## Quick AI and conversations

**Raycast** · [Quick AI](https://manual.raycast.com/ai/quick-ai) · [AI chat](https://manual.raycast.com/ai/ai-chat) · [Screen awareness](https://manual.raycast.com/ai/screen-awareness) · [AI commands](https://manual.raycast.com/ai/ai-commands) · [Dictation](https://manual.raycast.com/ai/dictation) · [AI privacy](https://manual.raycast.com/ai/raycast-ai-privacy-security)

**Cut and Run** · [AskAI](../Sources/MaceyCore/AskAI.swift) · [AskAIScreenModel](../Sources/MaceyKit/AskAIScreenModel.swift) · [AnswerView](../Sources/MaceyKit/Views/AnswerView.swift) · [SlaudeAIService](../Sources/MaceyKit/SlaudeAIService.swift) · [LauncherModel](../Sources/MaceyKit/LauncherModel.swift) · [AskAIScreenModelTests](../Tests/MaceyKitTests/AskAIScreenModelTests.swift) · [APIKeyStore](../Sources/MaceyKit/APIKeyStore.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Ask from the launcher | Present | Pro | Start Quick AI from a command, fallback or Tab. Stream the answer and ask follow-ups in the same panel. | Tab submits nonempty root text when a key is present. Ask AI streams Claude responses, sends completed turns as context, supports stop and retry after interruption, and can start a new chat. |
| Use the response | Partial | Pro | Paste back or copy, copy code, change wrapping and regenerate a successful turn with the same or a different model. | Answers and individual code blocks can be copied. No paste-back preference, wrap control or explicit regeneration of a completed answer. |
| Continue a conversation | Partial | Pro | Transfer history, attachments and model into AI Chat, or step through recent Quick AI conversations. | ⌘Return opens a new claude.ai page with up to 4,000 characters of transcript or the initial question in the URL query. It does not resume a native thread. Dismissal drops the screen and cancels streaming. |
| Keep a chat library | Missing | Pro | Search titles and messages, pin, archive, branch, recover deleted chats and work in a floating window with background notifications. | One unsaved session. New Chat clears it. No searchable transcript store or independent chat window. |
| Edit and steer a chat | Missing | Pro | Edit a message, queue or steer later instructions, search within the thread and compact long context. | Follow-ups cannot be submitted during a stream. Earlier completed turns are sent as text, without compaction or branching. |
| Attach context | Missing | Pro | Add files, images, clipboard items, notes or browser tabs. Inspect captured selection, controls and window contents before sending. | Requests accept text only. The app knows the prior front app for pasting and layouts but does not send its selection or screen to AI. |
| Run AI commands | Missing | Pro | Invoke built-in rewriting, explanation and code prompts or save a custom prompt with model, variables, tags and output behavior. | Ask AI uses a fixed system prompt. No prompt library, selection input, one-key grammar fix, highlighted changes or replace-selection action. |
| Dictate anywhere | Missing | Mixed | Insert speech into a field, note or AI chat. Set vocabulary, per-app styles and rewrite strength. Review history. The free allowance is 2,000 words once. | No recording, transcription, dictation history, voice hotkey or custom vocabulary. |

[Back to areas](#review-by-area)

## AI providers and cost controls

**Raycast** · [Bring your own key](https://manual.raycast.com/ai/bring-your-own-key) · [Bring your own subscription](https://manual.raycast.com/ai/bring-your-own-subscription) · [Local models](https://manual.raycast.com/ai/local-models) · [Custom providers](https://manual.raycast.com/ai/custom-providers) · [Extension models](https://manual.raycast.com/ai/extension-models) · [AI credits](https://manual.raycast.com/ai/ai-credits) · [AI chat](https://manual.raycast.com/ai/ai-chat)

**Cut and Run** · [AskAI](../Sources/MaceyCore/AskAI.swift) · [APIKeyStore](../Sources/MaceyKit/APIKeyStore.swift) · [SettingsModel](../Sources/MaceyKit/SettingsModel.swift) · [AskAIScreenModel](../Sources/MaceyKit/AskAIScreenModel.swift) · [SlaudeAIService](../Sources/MaceyKit/SlaudeAIService.swift) · [SlaudeAIServiceTests](../Tests/MaceyKitTests/SlaudeAIServiceTests.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Bring an API key | Partial | Pro | Raycast requires a paid plan for personal keys. It verifies keys for Anthropic, Google, OpenAI and OpenRouter and documents provider-specific routing. | A single Anthropic key in Keychain goes to the Anthropic client. No launcher account is required. A rejected key is handled at request time. Provider usage can cost money. |
| Choose a model | Partial | Pro | Compare model capabilities, hide models, set defaults for different tasks and choose automatic routing or reasoning effort. | Six fixed Claude entries. A single choice persists and can change in the panel. Effort is fixed to low. Model availability was not tested against a live account. |
| Use other providers | Missing | Pro | Connect Claude or ChatGPT subscriptions, local or remote Ollama, custom compatible endpoints or extension-provided models. | There is one concrete streaming backend. A Claude website handoff does not authenticate the native client with a subscription. |
| Track hosted AI usage | Missing | Pro | View plan credits, usage and model-specific availability, with optional top-ups. | No bundled AI service, balance, subscription tiers or cost meter. This matters only if Cut and Run offers hosted inference. |

[Back to areas](#review-by-area)

## AI tools and reusable workflows

**Raycast** · [AI extensions](https://manual.raycast.com/ai/ai-extensions) · [MCP](https://manual.raycast.com/ai/model-context-protocol) · [Browser extension](https://manual.raycast.com/browser-extension) · [Automations](https://manual.raycast.com/ai/automations) · [Presets](https://manual.raycast.com/ai/presets) · [Skills](https://manual.raycast.com/ai/skills) · [Projects](https://manual.raycast.com/ai/projects) · [Personalization](https://manual.raycast.com/ai/personalization)

**Cut and Run** · [AskAI](../Sources/MaceyCore/AskAI.swift) · [AskAIScreenModel](../Sources/MaceyKit/AskAIScreenModel.swift) · [SlaudeAIService](../Sources/MaceyKit/SlaudeAIService.swift) · [AppDelegate](../Sources/MaceyKit/AppDelegate.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| Act through tools | Missing | Pro | Call built-in or installed tools for Finder, Calendar, Reminders, Clipboard, Terminal and other services, with permission choices. | The stream carries answer text and finish events. It cannot invoke launcher actions or request approval for a tool call. |
| Connect MCP clients and servers | Missing | Pro | Install and authenticate Model Context Protocol servers, control tool access and selectively share Raycast capabilities with other clients. | No MCP client, server, server import, connection approval or shared tools. |
| Use browser context | Missing | Pro | Read open tabs with the companion extension. Pair a browser for history and bookmarks, and grant further permissions to interact with pages. | Only outgoing web links. No browser extension, pairing or tab access. |
| Schedule AI work | Missing | Pro | Run prompts once or on a recurring schedule, choose a destination chat, review results and manage runs on an awake device. | Requests start from the foreground screen and stop when the screen is torn down. There is no scheduler or background queue. |
| Reuse presets and skills | Missing | Pro | Save instructions, models and tools as presets. Discover and invoke reusable sets of instructions for particular tasks. | No editable assistant configuration beyond the selected model and key. Snippets can supply text only through manual insertion. |
| Organize work in projects | Missing | Pro | Group chats with instructions, project memory and a working directory. | There is no project state, workspace or conversation grouping. |
| Personalize across chats | Missing | Pro | Maintain a profile and inspect or manage remembered preferences across sessions. | The model choice persists. Conversation content has no cross-session memory or profile controls. |

[Back to areas](#review-by-area)

## Preferences and maintenance

**Raycast** · [Settings](https://manual.raycast.com/settings) · [Quickstart](https://manual.raycast.com/quickstart) · [Themes](https://manual.raycast.com/themes) · [Wrapped](https://manual.raycast.com/wrapped)

**Cut and Run** · [AppDelegate](../Sources/MaceyKit/AppDelegate.swift) · [SettingsModel](../Sources/MaceyKit/SettingsModel.swift) · [SettingsView](../Sources/MaceyKit/Views/SettingsView.swift) · [LauncherPanel](../Sources/MaceyKit/LauncherPanel.swift) · [LauncherModel](../Sources/MaceyKit/LauncherModel.swift) · [Theme](../Sources/MaceyKit/Theme.swift) · [SettingsTests](../Tests/MaceyKitTests/SettingsTests.swift) · [PanelFrameTests](../Tests/MaceyKitTests/PanelFrameTests.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| ★ Start at login and use the menu bar | Partial | Core | Launch at login and choose whether the menu bar icon is visible. | The icon offers Show, Settings and Quit. No in-app login item registration or option to hide the icon. |
| Control the launcher window | Partial | Core | Choose mouse, active-window or primary display, adjust reset delay and configure Escape and Space behavior. | A non-activating panel follows the mouse display, hides on lost focus and resets on reopening. Escape closes actions, goes back, clears a root query or dismisses, in that order. |
| Adjust appearance | Partial | Core | Choose system, light or dark appearance, interface size and compact mode with optional favorites. | A 760-point dark panel adapts its height to content. No light mode, density control or collapsed empty state. |
| Create themes | Missing | Pro | Edit colors and gradients, switch themes and share or import them. | Colors and sizes are Swift constants. No theme library or editor. |
| Configure preferences | Partial | Core | Search settings, choose region and input source, customize individual extensions, configure connection settings and view release information. | General and Shortcuts cover toggles, key and model management, permission notices and bindings. No preference search, regional override, input switching or connection settings. |
| Check for updates | Missing | Core | Use About for version information, update checks, release notes and support. | No comparable in-app updater, release notes or feedback flow in this project. |
| Review usage | Missing | Core | Wrapped summarizes eligible users’ yearly app and command activity as a seasonal feature. | Usage records support ranking only. There is no user-facing usage report. |

[Back to areas](#review-by-area)

## Backup, sync and organizations

**Raycast** · [Import and export](https://manual.raycast.com/import-export) · [Cloud sync](https://manual.raycast.com/cloud-sync) · [Shared features](https://manual.raycast.com/teams/shared-features) · [Enterprise](https://manual.raycast.com/enterprise) · [Plans](https://www.raycast.com/pricing)

**Cut and Run** · [AppSupport](../Sources/MaceyKit/AppSupport.swift) · [ClipboardStore](../Sources/MaceyKit/ClipboardStore.swift) · [SnippetStore](../Sources/MaceyKit/SnippetStore.swift) · [SystemServices](../Sources/MaceyKit/SystemServices.swift) · [HotKeySettings](../Sources/MaceyKit/HotKeySettings.swift) · [APIKeyStore](../Sources/MaceyKit/APIKeyStore.swift) · [AppSupportTests](../Tests/MaceyKitTests/AppSupportTests.swift)

| Workflow | Status | Access | Raycast for Mac | Cut and Run today |
|---|---|---|---|---|
| ★ Back up and restore | Missing | Core | Export an encrypted configuration, restore selected categories, recover from automatic backups or export just snippets and links as JSON. | Local JSON and defaults survive restarts. The app migrates its own prior data, but provides no user-facing backup, selective restore or Raycast import. |
| Schedule exports | Missing | Pro | Set frequency, destination, retained copies and behavior on battery. | No scheduled backup jobs or retention settings for exports. |
| Sync between Macs | Missing | Pro | Choose categories such as snippets, themes, chats and layouts. Manage devices or delete cloud data. Clipboard history stays local. | Files and preferences remain on one Mac. No account, sync transport, conflict resolution or device settings. |
| Share team resources | Missing | Org | Publish shared snippets, Quicklinks, AI commands, presets, dictation styles and private extensions. Free teams have sharing limits. | One local user library. No team membership, ownership, permissions or private catalog. |
| Administer a deployment | Missing | Org | Manage identity and provisioning with SAML, SCIM and MDM. Control clipboard history, sync, AI providers, extensions and MCP availability. | No organization identity layer, centralized policy management or enterprise deployment controls in the app. |

[Back to areas](#review-by-area)
