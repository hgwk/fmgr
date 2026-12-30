# fmgr Backlog

Planned improvements and ideas, roughly ordered by priority.

## P1 — Agent Collaboration & Cloud Context

- [x] **Sidebar Bookmark Auto-Nesting Tree (`Auto-Nest Subfolders`)**
  - Preserves flat `pinnedFolders` storage while visually nesting subdirectories under their nearest bookmarked ancestor within each section (NFC-normalized `/` boundary matching, expand/collapse disclosure buttons, toggleable per workspace).
- [x] **Drop Stack / Temporary Stash (`STASH`, `⇧⌘B` toggle, `⌘E` add selection)**
  - Collapsible floating shelf holding unique file/folder references (NFC-normalized dedup) for drag-out (`Drag All` or individual chips), `Copy Here`, `Move Here`, `Zip Here…` (symlink staging, duplicate basename safe), and `Copy Paths` (NFC).
- [x] **Bidirectional Agent Context (`fmgr current --json`, `fmgr selection` / `sel --json`)**
  - Keeps single-writer `DistributedNotificationCenter` IPC while atomically publishing `live-state.json` (`pid`, active workspace/badge, left/right pane paths, active pane, selected paths, `updatedAt`) for read-only CLI inspection and `xargs -0` pipelines.
- [x] **Send Selection to Terminal Agent Pane (`⌃⇧R`)**
  - Pure-Foundation `TerminalPaneBridge` discovers live terminal shell blocks via optional `rex` CLI (gracefully reports when unavailable), injects NFC-normalized shell-escaped paths (with optional `@` prefix) without sending Enter, and adds an optional `"Open in Terminal Split"` (`rex split -c <dir>`).
- [x] **`RX` LED Inbox / Recent Agent Drops** *(implemented `--from` / `--note` on `fmgr [open]` + clickable `RX` LED inbox popover)*
  - Optional metadata flags (`--from`, `--note`) on `fmgr [open]` (backward-compatible with existing CLI invocations; dedicated `fmgr drop` alias still optional).
  - Clicking the bottom `RX` LED opens a transient stream of the last 10 recent agent-delivered items (timestamp, sender pill, memo, quick jump).
  - ~~Agent smart path copy (`⇧⌥⌘C`)~~: implemented (NFC-normalized, newline-joined).
- [x] **60s Highlight for Recently Changed Files (`⇧⌘J` Select Latest Change)**
  - Reuses the `O_EVTONLY` directory watcher with a 60s TTL `RecentChangeTracker` to show a subtle `5×5pt` cobalt dot on newly created/modified entries (zero idle timers) and `⇧⌘J` to select/reveal the latest change (falling back to most recently modified file) for instant `Space` Quick Look.
- [x] **Foundation Cloud Status (`dataless` / `☁️`) & Collapsible `LOCATIONS`**
  - Shows cloud-only (`icloud.and.arrow.down`) and downloading (`arrow.down.circle`) badges via `URLResourceKey.ubiquitousItemDownloadingStatusKey`, `ubiquitousItemIsDownloadingKey`, and `SF_DATALESS`, with a `"Download Now"` context-menu action (`startDownloadingUbiquitousItem(at:)`).
  - Resolves symlinked cloud mounts (e.g., `~/Google Drive`) before querying resource keys.
  - Collapsible sidebar `LOCATIONS` section below `RECENT` (`Google Drive`, `iCloud Drive`, mounted `/Volumes`, persisted collapse state).

## P2 — Mid-Term Features

- [x] **File Operation Undo (`⌘Z` / `⇧⌘Z`)**
  - Pure-Foundation collision-safe `FileUndoStack` (depth 50) for rename, move (clipboard, drag-and-drop, other pane, Stash), and trash operations with exact-move validation and dynamic `Undo`/`Redo` menu titles.
- [x] **Dual-Pane Diff & `fmgr diff A B`** *(archive-before-overwrite sync shipped in v0.3.0)*
  - Pure-Foundation `DirectoryDiff` comparing panes by canonical NFC filename, size, mtime, and chunked SHA-256 (`=`, `↑`, `↓`, `≠`, `+`), skipping cloud-only/dataless files; Compare mode (`⌃⌘D`), Differences Only (`⌃⌥⌘D`), and `fmgr diff <dirA> <dirB> [--json]`.
- [x] **Multi-Selection Batch Rename (`F2`)**
  - Two-phase safe rename sheet with live Before → After preview supporting literal/regex find & replace, prefix/suffix (before extension), zero-padded sequence numbering, version bump (`_v01` → `_v02`), `YYYYMMDD_` date token, APFS case-insensitive collision detection, and single-step `FileUndoStack` integration.
- [x] **Inspector (`⌥⌘I`) Rich Metadata, SHA-256 & Git Status** *(`.pptx`/`.xlsx` summaries shipped in v0.3.0)*
  - Async `FileRichMetadata` (skips dataless/cloud-only files): 8-char SHA-256 prefix (`<= 64 MB`), PDF page count (`PDFKit`), text line count/heading/12-line snippet, Office lock detection (`~$*`), and 1-line Git status summary (1.5s timeout, `GIT_OPTIONAL_LOCKS=0`).
- [x] **Version Stack Folding (`⌃⌘V`)**
  - Pure-Foundation `VersionStackGrouper` collapses sibling `_v01`/`-v2`/` v10` files numerically under the latest draft with a compact `+N` badge (NFC/NFD safe, date tie-break, skips standalone `v01`, dirs, and `~$*`).
- [x] **Office Lock Badges & Sidecar Folding (`⌃⌘M`)**
  - Computes Office `~$*` lock status in `O(n)` before folding so locked `.docx`/`.xlsx`/`.pptx` files keep an orange `lock.fill` badge even when `~$*` is hidden; dims visible `~$*` lock files and toggles folding of `~$*` + `.transcript.json`/`.reviews.json`/`.release-reuse.json`/`.meta.json` sidecars with status-bar folded counts (`(N folded)`).
- [x] **Scoped Subtree Search via `NSMetadataQuery` (`⇧⌘F`)**
  - Debounced Spotlight query scoped strictly below the active folder with filename, extension, and recency (`Any time` / `24h` / `7 days` / `30 days`) filters, `Space` Quick Look, and jump-to-parent selection (`↩` / `⌘↩` / `⌥↩`).
- [x] **Thumbnail Grid View (`⌥⌘4`)**
  - Transparent `NSCollectionView` + `QLThumbnailGenerator` grid view with `NSCache` (capped at 256), cloud-only skip safety, corner status badges (lock, cloud, recent-change dot, `+N` version pill, diff badge), 3-segment neon mode switch, and 1-click `ImageIO` 2048px JPEG web-copy export.
- [x] **Full History View (`⌘Y`) & `<`/`>` Back/Forward Tab History Menu**
  - Sheet displaying visited folders newest-first with live search, visit count, timestamps, `Clear History` confirmation, and `↩` / `⌘↩` / `⌥↩` navigation.

## P3 — Polish & Refactoring

- [x] **Column View Initial Item Count**: ensure the status bar shows item count immediately on directory entry rather than just the folder name.
- [x] **List View `Date Modified` Format**: unify with Inspector's compact `yyyy-MM-dd HH:mm` format to prevent truncation.
- [x] **Sidebar Selection Pill Spacing**: inset disclosure chevron and icon cleanly inside the rounded selection pill.
- [x] **Recent Downloads Mini-Section & Terminal Pane Split Option**
  - Collapsible `DOWNLOADS` sidebar section showing the 5 most recent items in `~/Downloads` (collapsed by default, drag-out `.fileURL`, jump-to-parent selection), plus optional `"Open in Terminal Split"` (`rex split -c <dir>`) leaving default `⌥⌘↩` Terminal.app intact.
- [x] **Split Near-300-Line Files**: split `SessionTabActions` (+ `SessionNavigationActions`), `PaneLayoutAndActions` (+ `PaneChromeViews`), `ColumnViewController` (+ `ColumnViewSelectionAndPreview`), `MainWindowController` (+ `MainWindowActions`), and `InspectorView`/`InspectorPreviewWell` (+ `InspectorViewLayout`, `InspectorActionButton`).

## v0.3.0 — Quality & Completeness

- [x] **Grid View Drag & Drop, Empty State & Testable Thumbnail Cache Key**
  - Extracted pure `GridThumbnailKey.make(path:modifiedAt:size:)` (already keyed by mtime + size; now unit-tested), unified empty placeholder (`"Folder is empty"`), and added Finder-compatible `.fileURL` drag-out and drop-in (`GridViewDragDrop.swift`, targeting hovered folder or `currentDirectoryPath`).
- [x] **Inline Single-Stack Expand/Collapse for Version Stacks (`+N` / `▾` Pill)**
  - Added `VersionGroupResult.expandedPaths` and clickable `+N` / `▾` pill buttons in List, Column (active column), and Grid views to expand/collapse one stack in-memory without disabling `⌃⌘V` globally.
- [x] **Office XML Summary (`.pptx` / `.xlsx`) in Inspector**
  - Pure-Foundation `OfficeXMLSummary` (`XMLParser` + `/usr/bin/unzip -p`, 64 MB cap, 1.5s timeout, skips cloud-only files) extracts `.xlsx` sheet names (up to 8 + `"+N more"`) and `.pptx` slide count + slide 1 title.
- [x] **Dual-Pane Sync with Archive-Before-Overwrite**
  - Pure-Foundation `DirectorySync` plans one-way `.onlyHere` / `.newerHere` file syncs (skipping directories & cloud-only/dataless files), archives overwritten copies to `Previous Versions/<stem>_<yyyyMMdd-HHmmss>.<ext>`, rolls back on copy failure, and exposes `File → Sync Newer to Other Pane…` during Compare mode.
- [x] **Light Mode Visual Audit**
  - Added `FMGR_APPEARANCE=light|dark` override for isolated QA and a `0.5pt` adaptive `labelColor @ 0.10` hairline border around real Grid View thumbnails so light document previews separate cleanly from the satin canvas.
- [x] **Multi-Window State Isolation**
  - Replaced single-window `static var` globals (`StashRuntime`, `FileUndoRuntime`, `CompareRuntime`, `LiveStateDebouncer`) with per-window `WindowRuntimeState` owned by `MainWindowController` and `onRecordUndo` callbacks. Also fixed Grid thumbnail `0.5pt` hairline letterboxing via `GridThumbnailKey.aspectFitSize`.
- [x] **GitHub Actions CI**
  - Added `.github/workflows/ci.yml` running `plutil -lint`, `make line-check`, `make test`, `make app`, and `codesign --verify` on `macos-15` for `main` pushes and PRs.

## v0.4.0 — Depth & Robustness

- [x] **Undo Support for Copy, New Folder & Zip Creation**
  - Extended `FileUndoAction` / `FileUndoStack` with `CreatedItemKind` (`.copy`, `.createFolder`, `.createZip`) so clipboard/drag/other-pane/Stash copy batches, `⇧⌘N` new folders, and `STASH` zips move to Trash on Undo (with partial-failure rollback) and restore with collision guards on Redo.
- [x] **Recursive Subtree Mode for Dual-Pane Compare & `fmgr diff -r`**
  - Added bounded, symlink-safe `DirectoryDiffRecursive` (ignores `.git`, `node_modules`, `.build`, `DerivedData`, `.DS_Store`; skips cloud-only hashing; `maxEntries` + wall-clock timeout with `truncated`/`truncationReason`), `fmgr diff -r|--recursive [--json]`, and `View → Recursive Compare` rolling nested differences onto top-level folder badges.
- [x] **Persistent Trash Undo History Across Restarts**
  - Added `FileUndoHistoryStore` persisting the last 30 `.trash` undo batches atomically to `trash-undo-history.json` alongside `session.json` (respects `FMGR_SESSION_PATH`), pruning batches with missing Trash items and recovering cleanly from corrupt/missing files.
- [x] **Column View Inline Compare Badges & Active-Column Sync**
  - Stored `activeDiffBadges` / `hideIdenticalInCompare` on `ColumnViewController` so async `render()` and `applyFilter()` preserve Compare badges, `Differences Only` filtering, `activeColumnCount`, and unified status summaries across List, Column, and Grid views.
- [x] **Light Mode Audit of Sheets & Popovers + Empty-State Polish**
  - Audited and visually captured `STASH` tray, `BatchRename` sheet, `History` sheet, `SubtreeSearch` sheet, `TerminalPane` popover, and `RX` Inbox popover in both Light and Dark appearances; fixed collapsed `Replace`/`Suffix` inputs in `BatchRename`, added centered empty states without zebra stripes in `History` & `SubtreeSearch`, replaced faint `.tertiaryLabelColor` hints/empty labels and missing-stash orange with adaptive high-contrast colors, added keyboard `Return`/`Esc` navigation to `AgentInbox`, and added accessibility labels/tooltips across controls.
- [x] **Multi-Window UI (`⌘N` New Window / `⇧⌘W` Close Window)**
  - Secondary windows use `SessionController(persistsToDisk: false)` via `makeDetachedCopy()` with isolated `WindowRuntimeState` (no `session.json` or `trash-undo-history.json` write races), responder-chain menu routing (`target: nil`), cascaded placement, and clean close lifecycle. Also added `totalCostLimit` on `IconCache` (16 MB) and `GridThumbnailCache` (48 MB).

## v0.5.0 — Polish & Flexibility

- [x] **Clamped Default Pane Proportions (`1:8:1` / `1:4:4:1`) & Reset Layout**
  - Added pure `PaneProportionCalculator` (`10%` sidebar clamped `200–314pt`, `10%` inspector clamped `286–394pt`, `>= 360pt` main floor with graceful tight-window scaling), applied on initial layout when no saved window frame exists, plus `View → Reset Layout Proportions` (`⌃⌘0`, resets visible panels and `0.5` dual-pane split ratio).
- [x] **Per-Side `maxEntries` Cap in `DirectoryDiffRecursive`**
  - Track scan caps independently for left and right subtrees so hitting `maxEntries` on the left never prematurely empties the right scan while keeping `truncated` / `truncationReason` reporting intact (`left maxEntries (N)`, `right maxEntries (N)`, `left+right maxEntries (N)`, or `timeout (Ns)`).
- [x] **Light Mode Sidebar Selection Pill Contrast Polish**
  - Added adaptive `FmgrTheme.sidebarSelectionFill` (`white @ 0.11` dark / `black @ 0.085` light) drawn with `effectiveAppearance.performAsCurrentDrawingAppearance` in `SidebarRowView` so Light Mode selection pills separate crisply on the frosted white card while preserving Dark Mode look.
- [x] **Optional `--ws-exact` Guard & Bookmark Alias Labels**
  - Added `--ws-exact` on `fmgr bm` (disabling substring workspace matching via `findWorkspaceIndex(..., exact: true)`), plus `bookmarkLabels` on `WorkspaceState`, CLI `--label <text|clear>` on `fmgr bm add`, and Sidebar `"Rename Label…"` / `"Clear Label"` context actions preserving the real folder path and tooltip.
- [x] **Structural Split of Near-300-Line Files**
  - Split 5 files with zero behavior changes: `SessionController.swift` (300 → 186) + `SessionChromeActions.swift` (124), `HistoryPanelController.swift` (299 → 229) + `HistoryPanelRowView.swift` (75), `SubtreeSearchPanelController.swift` (298 → 206) + `SubtreeSearchExecution.swift` (96), `PaneViewController.swift` (298 → 185) + `PaneReloadAndStatus.swift` (117), and `StashTrayView.swift` (295 → 222) + `StashDragAndDrop.swift` (76).
- [x] **Folder Usage Description Strings in `Info.plist`**
  - Added concise `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, and `NSDownloadsFolderUsageDescription` copy in `Resources/Info.plist`.

## v0.6.0 — Power User Workflows

- [x] **Action / Command Palette (`⇧⌘P`)**
  - Pure `CommandPaletteMatcher` (multi-token Unicode-safe ranking across title & breadcrumb `sectionPath`, enabled priority) + floating `NSPanel` UI (`View → Command Palette…`) walking `NSApp.mainMenu` live with responder-chain validation and shortcut badges *(inspired by Marta's Action Panel & Files' Command Palette)*.
- [x] **Archive Contents Preview (Read-Only `.zip` Peek)**
  - Pure `ZipArchiveSummary` inspects local `.zip` files via `/usr/bin/bsdtar -tf` (libarchive UTF-8/Korean safe; 1.5s timeout, 256 KB / 1,000-line cap, filters `__MACOSX`/`.DS_Store`, skips cloud-only files) and renders `Archive` count + selectable `Contents` preview inside Inspector Rich Info *(inspired by Yazi & Marta archive previews)*.
- [x] **Dual-Pane Copy/Move Keyboard Shortcuts (`F5` / `F6`) & Tab Cycle**
  - Added `F5` (`Copy to Other Pane`), `F6` (`Move to Other Pane`, skipping same-directory self-moves), and `⇧⌘[` / `⇧⌘]` (`Show Previous Tab` / `Show Next Tab` via pure `TabCycleCalculator`), with live `NSMenuItemValidation` disabling `F5`/`F6` when split view is closed, selection is empty, or focus is in a text field *(inspired by Double Commander & Marta)*.

## v0.7.0 — Selection & Storage Clarity

- [x] **Invert Selection (`Edit → Invert Selection`, `⇧⌘I`)** *(inspired by Yazi `Ctrl+R` & nnn `A`)*
  - Pure NFC-safe `SelectionPatternMatcher.invertedPaths` flips selection across visible entries in List (skipping date-group headers), Column (active column only, syncing inline preview), and Grid views, surfaced automatically in Command Palette (`⇧⌘P`).
- [x] **On-Demand Folder Size Calculation in Inspector** *(inspired by Yazi `what-size` / Files toggle / nnn disk usage)*
  - Pure bounded `FolderSizeCalculator` (symlink-safe, cloud-only/dataless skip, `maxEntries: 25_000`, `2.5s` timeout, cancellation flag) triggered strictly via Inspector `"Calculate"` button on selected directories with exact-bytes tooltips and stale-selection cancellation.
- [x] **Select by Pattern (`Edit → Select by Pattern…`, `⌥⌘F`)** *(inspired by nnn `/` filter & Double Commander `Num+`)*
  - Pure NFC-safe `SelectionPatternMatcher.matchingPaths` supports case-insensitive substrings and safe `*`/`?` globs (per-character escaped regex, collapsed `*`, zero ReDoS risk); 0-match leaves current selection intact with a transient status message.

## v0.8.0 — Everyday Developer Ergonomics

- [x] **Copy Relative Path** *(inspired by ForkLift & lf)*
  - Pure NFC-safe `RelativePathFormatter` picks the deepest matching bookmark root, opposite pane folder (when Split View is on), or active folder, falling back to absolute NFC paths; wired in `File` menu, item context menu, and Command Palette (`⇧⌘P`).
- [x] **Nonisolated Hardening for Pure `NSView` Overrides** *(from macOS 27 Swift 6 crash audit)*
  - Marked all 18 pure `override var wantsUpdateLayer: Bool { true }` getters and 3 pure `override func hitTest(_:) -> NSView? { nil }` overrides `nonisolated`, eliminating unnecessary MainActor executor checks (verified via `otool -tV`).
- [x] **Split Remaining Near-300-Line Files**
  - Split `DirectoryColumnView.swift` (299 → 222 + `DirectoryColumnTableHandling.swift` 81), `ListViewController.swift` (296 → 218 + `ListViewTableData.swift` 82), and `SettingsSheetController.swift` (296 → 184 + `SettingsSheetLayout.swift` 116) with zero behavior changes (all 44 `@objc` symbols preserved).

## v0.9.0 — Reliability & File Transfer UX

- [x] **Background File Transfers, Cancel, Partial-Failure Undo & Quit Guard** *(audit P1-4, P1-8, P1-9)*
  - Added `FileTransferRunner` + `PaneTransferActions` (`FileTransferCenter`): `F5`/`F6`, Move to Trash, Paste, and Drop run off the main thread with fixed start-time destinations, item-level progress, `File → Stop File Transfer` (`⌘.`), partial-failure Undo retention, and `AppDelegate` quit guard (`Wait for Completion` / `Quit Anyway` / `Cancel`, plus graceful `SIGTERM`/`SIGINT` drain). Note: Stash batch ops, Batch Rename, Compare Sync, and Undo/Redo execution are not yet tracked in the quit-guard counter.
- [x] **Preserve Multi-Selection on Reload**
  - Added pure NFC-safe `SelectionRestorer` wired into List, Grid, and Column (`active column`) views: same-folder reloads preserve surviving selections without jumping scroll, exclude hidden/filtered items, and defer to explicit single-path targets (paste, rename, CLI, navigation).
- [x] **Replace / Keep Both / Skip Conflict Prompt**
  - Added pure `TransferConflictPlanner` (case-insensitive, NFC/NFD-aware) and `TransferConflictPrompt`: one prompt per batch, defaulting to Keep Both. Replace is files-only, stages the incoming file before moving the existing one to Trash (never deletes permanently), and undoes in one `⌘Z`; same-folder copies keep the current duplicate behavior.
- [x] **Open With Submenu**
  - Added lazy `OpenWithMenuBuilder` (`arrow.up.forward.app`, `menuNeedsUpdate`) showing the intersection of apps able to open all selected files, default app first, plus `Other…`.
- [x] **Shared Type-Select in List, Column & Grid**
  - Added pure `TypeSelectMatcher` (NFC-normalized, case-insensitive prefix, repeated-letter cycling) and `GridTypeSelect`; List and Column use native table type-select on filenames. `Space` stays Quick Look. Grid v1 handles direct printable characters only; Hangul IME composition is not supported.
- [x] **Sync & Subprocess Hardening** *(audit P2-4, P2-6)*
  - `DirectorySync` stages the incoming copy beside the target before archiving the existing file, so a failed copy leaves the original in place. Terminal, Office, and ZIP helper processes escalate `SIGTERM` to `SIGKILL` on timeout and read pipes through locked buffers.

## v1.0.0 — Everyday Completeness

- [x] **Duplicate (`File → Duplicate`, context menu)**
  - Copies the selection beside the originals (`name copy`) through `FileTransferCenter`, using the items' own parent folder so Column View works too; selects the copies and undoes with `⌘Z`. No shortcut, because `⌘D` bookmarks folders.
- [x] **New Folder with Selection… (`File` menu, context menu)**
  - `FolderFromSelection` creates the folder and moves the selection in as one background job covered by the quit guard. A taken or invalid name moves nothing, a partial failure keeps Undo for the moved items, and a total failure leaves no empty folder.
- [x] **Copy Filename Only (`File` menu, context menu)**
  - Copies the NFC-normalized names of the selected items without their paths, one per line. No shortcut.
- [x] **Show Original (`File` menu, context menu)**
  - Enabled for a single selected symlink or Finder alias; opens the target's parent folder in the active pane and selects the target. A missing target shows a short error instead. No shortcut.
