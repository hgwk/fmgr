# fmgr agent guide

`fmgr` is a fast, lightweight, pure Swift 6 + AppKit macOS 14.2+ file manager (`com.hgwk.fmgr`).
No third-party Swift packages are used.

`CLAUDE.md` is a symlink to this file. Keep it that way.

## Rules

- Every `.swift` file under `Sources/`, `Tests/`, and `scripts/` must stay at or below 300 lines (`make line-check`).
- Name source files by responsibility (no `utils`, `helpers`, `common`, or `misc`).
- Never track build output: `.build/`, `build/`, `dist/`, `*.app` stay ignored.
- On Command Line Tools without Xcode, run `make test` (adds `swift-testing` framework flags).
- Do not run `make install` unless explicitly asked.

## Design & UX Direction

- **UX / Navigation Reference**: Chrome browser — tabs, `⇧⌘T`, `⌘F`, `⌘L` omnibox, `⌘1–9`, `<`/`>` history menu, `⌘Y` history, `⌘D` pin/bookmark, middle/⌘-click new tab.
- **Visual Reference**: neutral CNC metal chassis (dark gunmetal `#222428`/`#1A1C1F`, light satin silver `#E6E8EB`/`#D8DBE0`), `0.5pt` hairlines, recessed wells, and cobalt/azure accents (`#0880F7`, `#CFE2FF` dark / `#204493` light) reserved ONLY for active tab/pane LED indicators, focus, and selection.
- **Layout hierarchy (Option B — Floating Sidebars)**: full-bleed unified `canvasFloor` folder surface edge-to-edge with two floating rounded (`12pt`, `0.5pt` hairline, soft unclipped drop shadow) glass sidebars (`FloatingPanelView`): Bookmarks / Recent / Locations / Downloads on the left and File Inspector on the right (tabs live in the top strip), managed by `NSSplitViewController` so files are never occluded.
- **Hard constraints**: NO heavy grain/pixel-grid overlays or drop shadows behind file lists (scrolling speed & text clarity first); NO Doto font for filenames/paths (keep SF Pro / SF Mono `monospacedDigit` for zero bundle bloat); compact `6–12pt` corner radii.

## Layout

- `Sources/FmgrCore/` (pure Foundation, no AppKit/SwiftUI):
  - `FileEntry`, `CloudItemStatus`, `FileMetadata`, `FileRichMetadata`, `GitRepoInspector`, `OfficeXMLSummary`, `ZipArchiveSummary`, `FileSystemEngine`, `FileOperations`, `FileTransferRunner`, `FileReplacer`, `TransferConflictPlanner`, `FileUndoStack`, `FileUndoReplace`, `FileUndoHistoryStore`, `BatchRenamePlanner`, `FolderSizeCalculator`, `SelectionSummary`, `GridThumbnailKey`: model, FileProvider/dataless cloud status & download trigger, metadata & async rich metadata loader (SHA-256, text snippet, Office lock, `.pptx`/`.xlsx` XML & `.zip` contents summary, subprocess-free `.git/HEAD` branch read + opt-in hardened `git status`), FS protocol/local implementation, collision-safe naming/validation, item-level background transfer runner with partial-failure outcome & cancellation, destination name-conflict planning, collision-safe file Undo/Redo stack with one-step Trash-safe Replace undo + persistent Trash undo history, two-phase batch rename planner, bounded on-demand folder sizing, multi-selection summary, and thumbnail cache keys.
  - `DirectoryHistory`, `TabState`, `WorkspaceModel`, `BookmarkSections`, `BookmarkTree`, `BookmarkMarks`, `BookmarkLabels`, `SystemLocations`, `RecentDownloads`, `StashStore`: navigation stack, tab/pane/workspace/session snapshot models, 1-level bookmark sections, non-destructive auto-nesting tree view over flat `pinnedFolders`, bookmark status dots & colors, sidebar alias labels, CloudStorage/volume location discovery, recent `~/Downloads` preview, and temporary Stash reference store + zip staging.
  - `FuzzyMatcher`, `FolderEntryFilter`, `SubtreeSearchQuery`, `SidecarAndLockFilter`, `VersionStackGrouper`, `VisitHistory`, `RecentChangeTracker`, `FileDropValidator`, `PathCopyFormatter`, `RelativePathFormatter`, `SelectionPatternMatcher`, `SelectionRestorer`, `TypeSelectMatcher`, `CommandPaletteMatcher`, `DateGrouping`: fuzzy path scoring, in-folder filtering, safe `NSMetadataQuery` predicate builder & relative path formatter, Office lock detection & sidecar folding, version stack grouping, frecency visit history, watcher-driven 60s change tracking, drag-and-drop safety validation, NFC agent path formatting, relative path formatting, invert/pattern selection, reload multi-selection restoration, filename-prefix type-select, Command Palette ranking, and date-modified grouping.
  - `SplitResizeCalculator`, `PaneProportionCalculator`, `DirectoryDiff`, `DirectoryDiffRecursive`, `DirectoryDiffRecursiveModels`, `DirectorySync`, `ImageWebExporter`, `TerminalPaneBridge`, `TerminalAppOptions`: pure window-frame resizing math for dual-pane split open/close, clamped default `1:8:1` pane proportion math (`⌃⌘0` reset), depth-1 and bounded symlink-safe recursive dual-pane directory diff (`=`, `↑`, `↓`, `≠`, `+`, skipping dataless files), safe one-way Compare sync archiving overwrites into `Previous Versions/`, pure-`ImageIO` 2048px JPEG web-copy export, optional `rex`/`tmux` terminal-pane bridge (list panes, send NFC paths without Enter, clipboard fallback, open split), and preferred terminal bundle-ID registry.
  - `SessionStore`, `LiveStateStore`, `AgentDropHistory`, `SessionController`, `SessionDetachedCopy`, `SessionTabActions`, `SessionNavigationActions`, `SessionTabReordering`, `SessionChromeActions`, `SessionWorkspaceBookmarks`, `TabCycleCalculator`, `RemoteCommand`, `FmgrCLICommand`, `FmgrCLIUsage`, `FmgrCLIRunner`, `FmgrCLIBookmarkActions`, `FmgrCLIDiffActions`, `FmgrCLIOfflineActions`, `FmgrCLILiveStateActions`, `FmgrSkillInstaller`, `FmgrCLISkillActions`, `SettingsStatus`: atomic JSON session/live-state persistence, bounded RX agent-drop ring buffer, `@MainActor` state controller, non-persisting detached secondary-window session cloning, tab/navigation/bookmark/chrome-visibility actions, reordering, tab cycling, single-writer CLI context management, self-updating AI agent skill setup, and read-only CLI/signing status helpers.
  - `DirectoryWatcher`: single-directory `DispatchSource` (`O_EVTONLY`) watcher with debounce.
- `Sources/fmgr/` (AppKit):
  - `main`, `AppDelegate`, `RemoteCommandListener`, `MainMenu`, `MainWindowController`, `MainWindowActions`, `MainWindowLiveState`, `MainWindowStash`, `MainWindowUndo`, `MainWindowTabWiring`, `MainWindowWorkspacePrompts`, `MainWindowSplitResize`, `ResettableSplitView`: CLI/GUI entry, multi-window lifecycle (`⌘N` detached non-persisting secondary windows, `⇧⌘W` close window), live-state publisher, Stash batch actions, collision-safe Undo/Redo responder hooks, distributed-notification single-writer listener, SIGTERM/SIGINT flush, responder-chain menus, split resizing, divider double-click reset, shortcuts.
  - `TopTabStripView`, `TopTabItemView`, `TopTabNeonUnderglow`, `TopTabWorkspaceButton`, `UnifiedChromeBarView`, `ChromeNeonControls`, `OmniboxView`, `BreadcrumbBar`, `WindowGlassBackdrop`: full-window glass backdrop and 2-row Chrome-style top frame (`40pt` top tab strip beside traffic lights with tab-list menu, drag reorder, `.fileURL` drop & trailing Chrome-profile-style workspace switcher + full-width `40pt` navigation/omnibox strip with `⌘D` bookmark star and neon view switch).
  - `SidebarViewController`, `SidebarSectionModel`, `SidebarRowViews`, `SidebarDragAndMenus`, `BookmarkBadgeSupport`, `WorkspaceBadgePrompt`, `InspectorViewController`, `InspectorView`, `InspectorViewLayout`, `InspectorFolderSizeUI`, `InspectorRichInfoView`, `InspectorPreviewWell`, `InspectorActionButton`: floating left sidebar (`BOOKMARKS` drop-to-bookmark & reorder → `RECENT` top 10 → collapsible `LOCATIONS` → collapsible `DOWNLOADS` top 5), plus right file-info inspector (`QLThumbnailGenerator`, `ImageIO`, `PDFKit`, SHA-256, snippet, Office lock, Git branch + `Check Status`).
  - `DualPaneViewController`, `DualPaneCompare`, `PaneViewController`, `PaneLayoutAndActions`, `PaneChromeViews`, `PaneWiring`, `PaneReloadAndStatus`, `PaneSelectionActions`, `PaneTransferActions`, `FileTransferCenter`, `TransferConflictPrompt`, `PaneFindActions`, `PaneChangeTracking`, `PaneClipboardActions`, `ClipboardFileTransfer`, `FindBarView`: rounded pane canvas, dual-pane mini header & Compare mode (`⌃⌘D` / `⌃⌥⌘D`), in-folder find bar, 60s recent-change dot & `⇧⌘J` selection, Finder-compatible clipboard copy/paste/move, background transfer coordination (`⌘.` stop), one-per-batch Replace / Keep Both / Skip prompt, daily file actions.
  - `ListViewController`, `ListViewTableData`, `ListViewDragDrop`, `ListColumnHeaderView`, `ListGroupHeaderRow`, `FileTableView`, `SortMenuBuilder`, `ColumnViewController`, `ColumnViewSelectionAndPreview`, `DirectoryColumnView`, `DirectoryColumnTableHandling`, `ColumnEntryCellView`, `ColumnPreviewView`, `HorizontalScrollViews`, `GridViewController`, `GridViewSelection`, `GridViewDragDrop`, `GridTypeSelect`, `GridItemView`: list, multi-column, and `QLThumbnailGenerator` thumbnail grid views (`⌥⌘2` / `⌥⌘3` / `⌥⌘4`) with bidirectional Finder drag & drop and nested horizontal scroll forwarding.
  - `QuickJumpPanelController`, `QuickJumpResults`, `CommandPaletteController`, `CommandPaletteMenuCollector`, `HistoryPanelController`, `HistoryPanelRowView`, `SubtreeSearchPanelController`, `SubtreeSearchExecution`, `SubtreeSearchRowView`, `SettingsSheetController`, `SettingsSheetLayout`, `SettingsEnvironment`, `SettingsMarkColorsView`, `SettingsTerminalRow`: floating `⌘K` / `⌘P` / `⇧⌘G` panel, `⇧⌘P` menu Command Palette, `⌘Y` full visit history sheet, `⇧⌘F` Spotlight-backed scoped subtree search sheet, and `⌘,` Settings sheet (CLI link, Agent Skill, Signing status, indicator color pickers, preferred terminal app, browsing defaults).
  - `FloatingPanelView`, `StashTrayView`, `StashChipView`, `StashDragAndDrop`, `AgentActivityLED`, `AgentInboxPopoverController`, `TerminalPanePopoverController`, `BatchRenameSheetController`, `FileDropHandler`, `FmgrTheme`, `IconCache`, `QuickLookCoordinator`, `FileActionPrompts`, `ContextMenuBuilder`, `OpenWithMenuBuilder`.
- `Tests/FmgrCoreTests/`: swift-testing unit tests for `FmgrCore`.
- `scripts/render-icon.swift`: generates `Resources/AppIcon.icns` (`make icon`).

## Verify

```sh
plutil -lint Resources/Info.plist
make icon
make line-check
make test
make app && codesign --verify --strict --deep build/fmgr.app
```
