<p align="center">
  <img src="docs/images/icon-192.png" width="96" height="96" alt="fmgr app icon: a dark gunmetal squircle with a glowing cobalt floating tab bar and a crisp ice-white folder outline">
</p>

<h1 align="center">fmgr</h1>

<p align="center">A fast, context-preserving macOS file manager with floating glass sidebars, dual panes, and a CLI built for AI agents.</p>

<p align="center">
  <a href="https://github.com/hgwk/fmgr/actions/workflows/ci.yml"><img src="https://github.com/hgwk/fmgr/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014.2%2B-lightgrey" alt="Platform: macOS 14.2 or later">
  <img src="https://img.shields.io/badge/arch-Apple%20Silicon-lightgrey" alt="Architecture: Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
</p>

<p align="center"><b>English</b> · <a href="README.ko.md">한국어</a></p>

<p align="center">
  <img src="docs/images/hero.png" width="860" alt="fmgr in Dark Mode: Chrome-style tabs with pinned Docs and active Design tab, floating auto-nested Bookmarks and Cloud section sidebar, 4-column file browser, and File Info Inspector showing hero-cover.png">
</p>

`fmgr` is a lightweight standalone macOS file manager written in pure Swift 6 and
AppKit with zero third-party Swift packages. It keeps your working context
intact across named workspaces, pinned tabs, dual panes, and sessions, while
exposing a fast single-writer CLI and a subtle hardware-style `RX` LED for AI
agent workflows.

## Quick start

> **Let an AI agent install it:** Paste this into Claude Code, Codex, or Gemini CLI:
>
> ```text
> Read https://raw.githubusercontent.com/hgwk/fmgr/main/llms.txt and install fmgr (including CLI and agent skill) on this Mac.
> ```

**Option 1 — Homebrew (personal tap)**

```sh
brew install --cask hgwk/tap/fmgr
```

Release builds starting with `v1.0.1` are signed with Developer ID and notarized by Apple, so Gatekeeper accepts them without `xattr` workarounds.

**Option 2 — Download `.zip` (GitHub Releases)**

Download the latest `fmgr-*-arm64.zip` from [Releases](https://github.com/hgwk/fmgr/releases),
unzip it, and drag `fmgr.app` into `/Applications`, then link the CLI:

```sh
mkdir -p ~/.local/bin && ln -sf /Applications/fmgr.app/Contents/MacOS/fmgr ~/.local/bin/fmgr
```

**Option 3 — Build from source** *(recommended if you have Command Line Tools; no Gatekeeper warning)*

You need **macOS 14.2 or later** on Apple Silicon and the **Xcode Command Line
Tools** (`xcode-select --install`). No full Xcode install and no third-party
dependencies are required.

```sh
git clone https://github.com/hgwk/fmgr && cd fmgr
make install
make install-cli
open /Applications/fmgr.app
```

`make install` replaces `/Applications/fmgr.app` (sending `SIGTERM` gracefully
so the session flushes first). `make install-cli` symlinks `~/.local/bin/fmgr`
to the app binary so CLI commands run instantaneously without booting AppKit.

## Features

<p align="center">
  <img src="docs/images/dual-pane.png" width="860" alt="fmgr dual-pane split view comparing Design and Releases side by side with a cobalt neon active-pane indicator">
</p>

<p align="center">
  <img src="docs/images/grid.png" width="860" alt="fmgr Thumbnail Grid View (Option+Cmd+4) with QuickLook thumbnails, version-stack +1 pill, Office lock badge, and floating sidebar">
</p>

- **Chrome-style 2-row top frame & workspaces:** Top tab strip aligned with the
  window traffic lights (`[▾]` open-tab menu, horizontal drag reorder, pinned
  tabs with home-path tracking and `↩` reset, `.fileURL` drop onto tabs, and a
  trailing workspace switcher pill with optional emoji/icon badges and
  `⌃⌥1`–`⌃⌥9` quick switching). Full-width navigation and omnibox row below
  (hold or right-click `<`/`>` for tab history menu, Back/Forward bring back each
  folder's last selection until you quit, `⌘L` inline path editing,
  `⌘D` bookmark star, neon view-mode switch).
- **Floating glass sidebars & Inspector:** Unified behind-window glass canvas
  with floating rounded cards for **Bookmarks / Recent** on the left and the
  **File Info Inspector (`⌥⌘I`)** on the right. Bookmarks stay flat on disk
  (`pinnedFolders`) while supporting **1-level sections**, **drag-to-bookmark**
  (`.link` — never moves files), and **auto-nesting tree display**
  (`Auto-Nest Subfolders` with NFC-normalized `/` boundary matching and
  expand/collapse chevrons). Inspector shows `QLThumbnailGenerator` previews,
  image dimensions (`ImageIO`), POSIX permissions, symlink targets, directory
  counts matched to hidden-file state, on-demand folder size (`Calculate`,
  bounded & cloud-safe), multi-selection summaries, async rich
  metadata (8-char SHA-256, PDF page count, text line count/heading/snippet,
  Office `~$` lock hint, `.xlsx` sheet names, `.pptx` slide count and first title, `.zip` archive contents peek — skipping cloud-only files), and
  the Git branch. Selecting an item only reads `.git/HEAD` and starts no `git`
  process; **Check Status** runs `git status` when you click it. The panel also has
  equal-width `Quick Look`, `Reveal`, `Terminal`, and `Copy Path` actions.
- **Dual-pane split (`⌘\`) & `STASH` shelf (`⇧⌘B` / `⌘E`):** Adjustable split
  view with automatic window width expansion and restoration clamped to screen
  bounds, active-pane LED highlight, Compare mode (`⌃⌘D` / `⌃⌥⌘D`, plus
  `View → Recursive Compare` for nested subtree roll-up) with safe
  one-way sync (`File → Sync Newer to Other Pane…`, archiving overwrites to
  `Previous Versions/`), and context actions to open, copy, or move
  items to the other pane. The collapsible **`STASH`** shelf holds references
  across folders (NFC-deduplicated) for single/batch drag-out, `Copy Here`,
  `Move Here`, collision-safe `Zip Here…`, and NFC `Copy Paths`. Zips are written with
  `bsdtar -H`, so names starting with `-` are never read as options and symlinks
  inside folders are stored as links, which avoids loops.
- **List (`⌥⌘2`), Column (`⌥⌘3`) & Grid (`⌥⌘4`) views:** Omnibox-styled rounded List View
  header, multi-column browser, and a transparent `NSCollectionView` +
  `QLThumbnailGenerator` thumbnail grid view (cloud-safe, `NSCache`-backed, with
  lock/cloud/change/version/diff corner badges). `View → Sort By` orders by name,
  date modified, size, or kind, and `Group by Date Modified` adds date sections in
  List View. `Fold Sidecars & Lock Files` (`⌃⌘M`, off by default) hides Office `~$*`
  lock files and `.transcript.json`, `.reviews.json`, `.release-reuse.json`, and
  `.meta.json` sidecars. Multi-select (`⌘A` / `⌥⌘A` /
  `Esc`), Finder-compatible clipboard
  (`⌘C` / `⌘V` / `⌥⌘V`), collision-safe Undo/Redo (`⌘Z` / `⇧⌘Z` for rename,
  move, trash, copy, new folder, zip creation, and extraction, with Trash undo persisted across restarts), 1-click **Save Web Copy (2048px JPEG)** (`ImageIO`, never
  upscales), bidirectional drag-and-drop with Finder and external
  apps (`Option`-drag copies), cached icons, and `Space` Quick Look. Typing the start
  of a filename selects it in all three views (Grid takes directly typed characters
  only, not Hangul IME composition). Reloading the same folder keeps a multi-selection.
  The context menu's **Open With** lists the apps that can open every selected file,
  default app first, plus `Other…`.
- **Background file transfers:** Copy or move to the other pane (`F5` / `F6`), Move to
  Trash, Paste, and Drop run in the background with progress in the status bar.
  `File → Stop File Transfer` (`⌘.`) stops after the current item. If some items fail
  or you stop early, `⌘Z` still undoes the finished ones, and quitting mid-transfer
  asks whether to wait. When names already exist in the destination, one prompt covers
  the whole batch: **Keep Both** (default), **Skip**, or **Replace**. Replace moves the
  existing files to the Trash and undoes with a single `⌘Z`; it is unavailable when a
  conflict involves a folder.
- **Duplicate & New Folder with Selection:** `File` menu, context menu, or `⇧⌘P`. Copies
  the selected items beside the originals, or moves them into a newly named folder.
  Undo a new folder with two `⌘Z`: the first moves the items back, the second removes it.
- **Finder tags:** Colored dots in every view, a `Tags` row in the Inspector, and a `Tags`
  submenu in the `File` and context menus. Custom tags and their colors are kept, and `⌘Z`
  restores each item's previous tags. `tag:red` in `⌘F` or `⇧⌘F` finds tagged items; a bare
  `tag:` finds every tagged item. Press `⌘R` to see tags changed in Finder.
- **Compress & Extract Here:** `File` menu, context menu, or `⇧⌘P`. `Compress` makes
  `name.zip`, or `Archive.zip` for several items. `Extract Here` opens `.zip`, `.tar`,
  `.tar.gz`/`.tgz`, `.tar.bz2`/`.tbz2`, and `.tar.xz`/`.txz`: a single top-level item lands
  directly, several land in a folder named after the archive. Nothing is overwritten, and one
  `⌘Z` moves the result to the Trash. Before writing anything it rejects paths outside the
  folder, links and special files, more than 10,000 items, or more than 2 GiB. Apps and
  frameworks often contain links, so open those archives in Finder. The download quarantine is
  copied to every extracted file. Password-protected archives are not supported.
- **Quick Jump (`⌘K` / `⌘P`), In-Folder Find (`⌘F`) & Recent Changes (`⇧⌘J`):**
  Floating frecency + bookmark fuzzy jumper (`⇧⌘G` prefills the current folder;
  `↩` active tab, `⌘↩` new tab, `⌥↩` other pane), instant per-pane in-memory
  filtering with match counts, and a subtle `5×5pt` cobalt dot highlighting
  watcher-detected creations/modifications for 60 seconds (`⇧⌘J` selects the
  latest change, falling back to the most recently modified file).
- **CloudStorage, dataless badges & `LOCATIONS`:** Enumerates symlinked mounts
  such as `~/Google Drive`, counts their children accurately in Inspector, and
  watches the resolved target inode via `O_EVTONLY` kqueue while preserving
  logical paths for breadcrumbs and bookmarks. Cloud-only files show a subtle
  trailing download badge (`SF_DATALESS` / `ubiquitousItemDownloadingStatusKey`)
  with a **Download Now** context-menu action, and a collapsible **`LOCATIONS`**
  sidebar section lists CloudStorage mounts (account suffixes stripped) and
  mounted volumes, followed by a collapsible **`DOWNLOADS`** mini-section
  (collapsed by default) showing the 5 most recent items with `.fileURL` drag-out
  and jump-to-parent selection. Unreadable folders report inline errors in both List and
  Column views.
- **Agent CLI & `RX` activity LED:** Single-writer IPC over
  `DistributedNotificationCenter` plus atomic `live-state.json` publishing so
  scripts and AI agents can query or steer the running window. A quiet `6×6pt`
  LED at the bottom-right corner blinks once (ice-blue) on read queries and
  three times (cobalt) on actions, with zero timers when idle; clicking it opens
  a compact **Agent Inbox** popover showing the last 10 delivered paths with
  optional `--from` sender badges and `--note` memos.

## CLI

Running `fmgr` with arguments executes in CLI mode directly inside the app
binary (no AppKit startup). When the GUI is running, mutations are routed via
`DistributedNotificationCenter` so `session.json` keeps a single writer.

```sh
fmgr .                                 # Open current directory (-n new tab, -s other pane)
fmgr -n /path/to/report.pdf --from agent --note "final draft"
                                       # Open parent folder, pre-select file, attach inbox metadata
fmgr -s ~/Downloads                    # Open in the other split pane
find . -maxdepth 1 -name '*.pdf' -print0 | fmgr select -0 -
                                       # Select items of one folder together (or: select <path>...)
cd "$(fmgr j work)"                    # Jump via frecency/bookmark fuzzy match (--list, --open, -n N)

fmgr ws                                # List workspaces (ws list --json)
fmgr ws switch 2                       # Switch by index, badge, or name (shorthand: fmgr switch 2)
fmgr ws new Lab --badge 🧪             # Create workspace with optional emoji badge
fmgr ws rename Lab Experiments         # Rename workspace
fmgr ws badge Lab clear                # Set or clear workspace badge
fmgr ws rm Experiments                 # Delete workspace (guards last remaining workspace)

fmgr bm                                # List active workspace bookmarks (bm list --json)
fmgr bm list --details                 # Add mark, color, label, and section (tab-separated, or with --json)
fmgr bm add .                          # Bookmark directory (file paths bookmark parent folder)
fmgr bm rm .                           # Remove bookmark
fmgr bm --ws 2 --json                  # List another workspace's bookmarks (index, badge, or name)
fmgr bm add --ws 💼 ~/Projects/acme    # Bookmark into that workspace; the active one stays put
fmgr bm rm --ws Works ~/Projects/acme  # Remove from that workspace only
fmgr bm list --ws Works --mark active --json
fmgr bm add --ws Works --mark active ~/Projects/acme
fmgr bm add --ws Works --mark active --color purple ~/Projects/acme   # Custom dot color (or #RRGGBB / default)
fmgr bm add --ws Works --ws-exact --label "Acme API" ~/Projects/acme-api-service
fmgr bm rm --ws Works --mark active ~/Projects/acme   # Removes dot; keeps manual bookmarks
fmgr bm list --ws Works --section Active --json
fmgr bm add --ws Works --section Active ~/Projects/acme
fmgr bm rm --ws Works --section Active ~/Projects/acme

fmgr tabs --all --json                 # List open tabs (--all includes all workspaces)
fmgr tab pin                           # Toggle pin on active tab
fmgr tab reset                         # Return pinned active tab to its home folder
fmgr tab close 2                       # Close active tab or 1-based index
fmgr reopen                            # Reopen last closed tab
fmgr recent -n 10 --json               # List recent visited folders

fmgr current --json                    # Live GUI workspace, pane paths, and selection (exits 1 if the GUI isn't running)
fmgr diff [-r] dirA dirB --json        # Compare two directories (-r recursive subtree, or omit -r/--json for GUI diff)
fmgr selection --null                  # Selected paths, NUL-delimited (alias: sel, -0, --json)
```

Errors exit 1 with a message on stderr. With `--json`, stdout also gets
`{"error":"<message>"}`, so check the exit code before parsing. An unknown
workspace target for `ws switch`, `rename`, `badge` or `rm` is rejected before
anything is sent to the running app.

`--ws <target>` on `bm`, `bm list`, `bm add` and `bm rm` works on another
workspace without switching to it. `<target>` resolves like `ws switch` (1-based
index, badge, or name); an unknown target exits 1 and changes nothing, and `add`
never duplicates a bookmark that is already there. With the GUI running the
change still goes through `DistributedNotificationCenter`, so `session.json`
keeps a single writer.

Name matching falls back to a substring, so `--ws Work` can match `Homework`; add
`--ws-exact` to require the full name, badge, or index. `--label <text>` on
`bm add` sets a short sidebar alias and `--label clear` removes it (also
**Rename Label…** / **Clear Label** in the sidebar context menu); the folder
itself is never renamed.

Use **`⇧⌥⌘C`** (or the context menu's **Copy Agent Paths (NFC)**) to copy
selected paths normalized from macOS NFD to NFC and joined by newlines.

### AI Agent Skill Setup

Install a tiny self-updating skill stub into `~/.agents/skills/fmgr/SKILL.md`
(and symlink it into `~/.claude/skills/fmgr` and `~/.gemini/skills/fmgr` when
those directories exist):

```sh
fmgr skill setup                       # Install stub and link detected agent dirs
fmgr skill status                      # Inspect canonical stub and symlink states (--json)
fmgr skill show                        # Print the live CLI guide from this binary
fmgr skill remove                      # Cleanly remove stub and managed symlinks
```

You can also run setup from the menu bar via **fmgr → Settings… (`⌘,`)**
(which also manages `~/.local/bin/fmgr`, shows signing status, picks the
preferred app for **Open in Terminal**, and toggles browsing defaults) or **fmgr → Set Up Agent Skill…**.
Because the stub delegates to `fmgr skill show`, upgrading `fmgr` updates the
guide automatically with no stale skill copy.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Settings sheet (CLI, skill, signing, defaults) | `⌘,` |
| Focus address bar / omnibox | `⌘L` |
| Quick Jump / Go to Folder | `⌘K` or `⌘P` / `⇧⌘G` |
| Command Palette (all menu actions) | `⇧⌘P` |
| Full visit history panel | `⌘Y` |
| Select latest changed / modified item | `⇧⌘J` |
| In-folder Find Bar / Find in Subfolders (`NSMetadataQuery`) | `⌘F` / `⇧⌘F` |
| Quick Jump target (active / new tab / other pane) | `↩` / `⌘↩` / `⌥↩` |
| New window / Close window | `⌘N` / `⇧⌘W` |
| New tab / Close tab / Reopen closed tab | `⌘T` / `⌘W` / `⇧⌘T` |
| Switch tab (1–8 / last tab) / Previous or next tab | `⌘1`–`⌘8` / `⌘9` / `⇧⌘[`, `⇧⌘]` |
| Pin tab / Bookmark folder | `⌃⌘P` / `⌘D` |
| Toggle sidebar / Inspector / Hidden files | `⌃⌘S` / `⌥⌘I` / `⇧⌘.` |
| Reset layout proportions (`1:8:1` / `1:4:4:1`) | `⌃⌘0` |
| Fold sidecars & Office lock files | `⌃⌘M` |
| Fold older file versions (`+N` badge) | `⌃⌘V` |
| Toggle Stash shelf / Add selection to Stash | `⇧⌘B` / `⌘E` |
| New workspace / Switch workspace | `⌃⌘N` / `⌃⌥1`–`⌃⌥9` |
| Toggle dual pane / Focus left or right pane | `⌘\` / `⌃⌥←`, `⌃⌥→` |
| Copy / Move selection to other pane *(macOS may need `Fn+F5`/`Fn+F6`)* | `F5` / `F6` |
| Stop File Transfer (after the current item) | `⌘.` |
| Compare panes / Differences only | `⌃⌘D` / `⌃⌥⌘D` |
| List view / Column view / Grid view | `⌥⌘2` / `⌥⌘3` / `⌥⌘4` |
| Back / Forward / Enclosing folder / Reload | `⌘[` / `⌘]` / `⌘↑` / `⌘R` |
| Select All / Deselect All / Invert Selection | `⌘A` / `⌥⌘A` / `⇧⌘I` |
| Select by Pattern (substring or `*`/`?` glob) | `⌥⌘F` |
| New folder / Rename or Batch Rename / Move to Trash | `⇧⌘N` / `F2` / `⌘⌫` |
| Duplicate / New Folder with Selection… | `File` / context menu |
| Compress / Extract Here | `File` / context menu |
| Finder tags: set / find | `Tags` submenu / `tag:red` in `⌘F` or `⇧⌘F` |
| Quick Look | `Space` |
| Select by typing a filename prefix (List / Column / Grid) | Type letters |
| Copy / Paste / Move Item Here | `⌘C` / `⌘V` / `⌥⌘V` |
| Undo / Redo file operation (rename, move, trash, copy, new folder, zip, extract, tags) | `⌘Z` / `⇧⌘Z` |
| Copy Path / Copy Agent Paths (NFC) | `⌥⌘C` / `⇧⌥⌘C` |
| Copy Relative Path (bookmark, other pane, or folder) | `File` / context menu |
| Copy Filename Only (one name per line) | `File` / context menu |
| Open With (apps that can open every selected file) | context menu |
| Open in Terminal / Reveal in Finder | `⌥⌘↩` / `⌥⌘R` |
| Show Original (jump to the target of a symlink or Finder alias) | `File` / context menu |
| Open in Terminal Split (requires `rex`) | `File` / context menu |
| Send selection to terminal pane (`rex` / `tmux`, clipboard fallback) | `⌃⇧R` |

## Signing and permissions

By default `fmgr` is signed ad hoc (`CODESIGN_ID=-`), so macOS ties folder
access permissions (Desktop, Documents, Downloads, iCloud/Google Drive) to the
binary's `cdhash`. Because every rebuild changes the `cdhash`, macOS TCC treats
the rebuilt app as a new app and re-prompts for folder access.

To keep folder permissions stable across local rebuilds without an Apple
Developer account ($0), create a self-signed **Code Signing** certificate named
`fmgr Local` in your login keychain (either via **Keychain Access → Certificate
Assistant → Create a Certificate…** with Identity Type *Self-Signed Root* and
Certificate Type *Code Signing*, or via macOS's built-in LibreSSL):

```sh
TMP=$(mktemp -d) && trap 'rm -rf "$TMP"' EXIT && chmod 700 "$TMP"
cat > "$TMP/ext.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = fmgr Local
[ext]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/ext.cnf" -extensions ext
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -out "$TMP/fmgr.p12" \
  -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -passout "pass:$PASS"
security import "$TMP/fmgr.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
  -P "$PASS" -T /usr/bin/codesign
```

*(Uses `/usr/bin/openssl` LibreSSL so PKCS#12 imports cleanly into Keychain even
if Homebrew OpenSSL 3/4 is installed.)*

Then build and install with that certificate:

```sh
CODESIGN_ID="fmgr Local" make install
codesign -dr - /Applications/fmgr.app
```

Confirm the designated requirement prints
`identifier "com.hgwk.fmgr" and certificate leaf = H"..."` instead of
`cdhash`. Switching from ad-hoc triggers one final prompt; afterwards, rebuilds
signed with `CODESIGN_ID="fmgr Local"` keep the same identity. If macOS still
re-prompts for an untrusted self-signed cert, open **Keychain Access →
`fmgr Local` → Trust → Code Signing → Always Trust**. Release `.zip` archives
continue to use ad-hoc signing (`CODESIGN_ID=-`) unless you supply a Developer
ID certificate.

`make install` sends `SIGTERM` to a running `fmgr` and waits briefly so
`session.json` is flushed and `live-state.json` is cleaned up before the bundle
is replaced.

## Development

| Command | What it does |
| --- | --- |
| `make test` | Runs Swift Testing unit tests (adds CLT swift-testing paths automatically). |
| `make line-check` | Fails if any `.swift` file in `Sources/`, `Tests/`, or `scripts/` exceeds 300 lines. |
| `make app` | Builds, assembles, and signs `build/fmgr.app`. |
| `make release-zip` | Packages `build/fmgr.app` into `dist/fmgr-<version>-arm64.zip` with SHA-256. |
| `make install` | Replaces `/Applications/fmgr.app`, quitting a running `fmgr` gracefully first. |
| `make install-cli` | Symlinks `~/.local/bin/fmgr` to the app binary for instant CLI use. |
| `make icon` | Regenerates `Resources/AppIcon.icns` from `scripts/render-icon.swift`. |
| `make clean` | Removes `.build/` and `build/`. |

`make help` lists every target. See [AGENTS.md](AGENTS.md) for architecture and
[BACKLOG.md](BACKLOG.md) for planned improvements.

## Licenses

`fmgr` is MIT licensed ([LICENSE](LICENSE)). It has zero third-party Swift
packages and zero bundled fonts; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
