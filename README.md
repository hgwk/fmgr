<p align="center">
  <img src="docs/images/icon-192.png" width="96" height="96" alt="fmgr app icon: dark gunmetal squircle with a cobalt floating tab bar and crisp white folder outline">
</p>

<h1 align="center">fmgr</h1>

<p align="center">A fast, local-first macOS file manager with floating glass sidebars, dual panes, and a CLI built for AI agents.</p>

<p align="center">
  <a href="https://github.com/hgwk/fmgr/actions/workflows/ci.yml"><img src="https://github.com/hgwk/fmgr/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014.2%2B-lightgrey" alt="Platform: macOS 14.2 or later">
  <img src="https://img.shields.io/badge/arch-Apple%20Silicon-lightgrey" alt="Architecture: Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
</p>

<p align="center"><b>English</b> · <a href="README.ko.md">한국어</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/hero-light.png">
    <img src="docs/images/hero.png" width="880" alt="fmgr main window with floating glass sidebars, Chrome-style tabs, Finder tag dots, and the File Info Inspector">
  </picture>
</p>

Pure **Swift 6 + AppKit** with zero third-party packages and zero bundled fonts. Built for macOS folders, cloud mounts, and terminal/AI agent workflows — intentionally skipping SFTP/S3/remote VFS bloat.

## Install

**Homebrew (recommended)**

```sh
brew install --cask hgwk/tap/fmgr
```

Release builds starting with `v1.0.1` are signed with Developer ID and notarized by Apple — Gatekeeper accepts them directly without `xattr` workarounds.

**Let an AI agent install it**

```text
Read https://raw.githubusercontent.com/hgwk/fmgr/main/llms.txt and install fmgr (including CLI and agent skill) on this Mac.
```

<details>
<summary><b>Other install options (GitHub Releases .zip / Build from source)</b></summary>

**GitHub Releases `.zip`**

Download `fmgr-*-arm64.zip` from [Releases](https://github.com/hgwk/fmgr/releases), unzip, move `fmgr.app` to `/Applications`, and link the CLI:

```sh
mkdir -p ~/.local/bin && ln -sf /Applications/fmgr.app/Contents/MacOS/fmgr ~/.local/bin/fmgr
```

**Build from source** *(macOS 14.2+, Apple Silicon, Xcode Command Line Tools)*

```sh
git clone https://github.com/hgwk/fmgr && cd fmgr
make install && make install-cli
open /Applications/fmgr.app
```

`make install` quits a running `fmgr` gracefully with `SIGTERM` so the session flushes first.

</details>

## Why fmgr

| | What you get |
| --- | --- |
| **Keep your context** | Named workspaces (`⌃⌥1`–`⌃⌥9`), Chrome-style pinned tabs with home-path reset, Back/Forward selection memory, and full session restore |
| **Work side by side** | Dual pane (`⌘\`) with optional Sync Navigation, Compare (`⌃⌘D` / recursive) with safe one-way sync archiving overwrites to `Previous Versions/`, and a cross-folder **`STASH`** shelf (`⌘E`) |
| **Everyday macOS basics** | List / Column / Grid views, marquee drag-to-select, native Finder tags with color fidelity & `tag:` filter, Batch Rename (`Rules \| Names`), hardened `Compress` / `Extract Here`, background transfers with byte progress across disks (click the status text for a progress popover with Stop), Replace / Keep Both / Skip, and folder Merge (replaced files go to the Trash), collision-safe Undo/Redo (`⌘Z`) |
| **Inspect safely** | On-demand folder size (Inspector, or `View → Calculate Folder Sizes` for the List view Size column, sortable; `≥` marks a partial total), `.zip` / `.xlsx` / `.pptx` peek, PDF pages, SHA-256, subprocess-free `.git/HEAD` branch display with opt-in **Check Status**, and CloudStorage dataless badges |
| **Built for AI agents** | Instant single-writer CLI inside the app binary (no AppKit boot), `fmgr select -0 -`, `fmgr diff -r`, `live-state.json`, self-updating `fmgr skill setup`, and a quiet `RX` activity LED & Agent Inbox |

<p align="center">
  <img src="docs/images/dual-pane.png" width="880" alt="fmgr dual-pane split view with List on the left, Thumbnail Grid on the right, Finder tags, and File Info Inspector">
</p>

<p align="center">
  <img src="docs/images/grid.png" width="880" alt="fmgr Thumbnail Grid View showing QuickLook previews, Finder tag dot clusters, and floating glass sidebar">
</p>

### Scope (by design)

- Local folders, external volumes, and mounted CloudStorage paths (`~/Google Drive`, iCloud Drive, etc.)
- No built-in SFTP/S3 client, no Lua plugin runtime, no background indexing database

## CLI at a glance

```sh
fmgr .                                                       # Open folder (-n new tab, -s other pane)
fmgr -n report.pdf --from agent --note "final draft"         # Open parent, select file, log to RX inbox
find . -maxdepth 1 -name '*.pdf' -print0 | fmgr select -0 -  # Multi-select items in one folder
cd "$(fmgr j work)"                                          # Frecency/bookmark fuzzy jump
fmgr current --json                                          # Live workspace, panes, and selection
fmgr diff -r dirA dirB --json                                # Recursive subtree diff
fmgr skill setup                                             # Install self-updating skill stub
```

<details>
<summary><b>Full CLI reference</b></summary>

Running `fmgr` with arguments executes directly inside the app binary with no AppKit startup. When the GUI is running, mutations route through `DistributedNotificationCenter` so `session.json` stays single-writer.

```sh
fmgr .                                 # Open current directory (-n new tab, -s other pane)
fmgr -n /path/to/report.pdf --from agent --note "final draft"
fmgr -s ~/Downloads                    # Open in the other split pane
find . -maxdepth 1 -name '*.pdf' -print0 | fmgr select -0 -
                                       # Select items of one folder together (or: select <path>...)
cd "$(fmgr j work)"                    # Fuzzy jump (--list, --open, -n N)

fmgr ws                                # List workspaces (ws list --json)
fmgr ws switch 2                       # Switch by index, badge, or name (shorthand: fmgr switch 2)
fmgr ws new Lab --badge 🧪             # Create workspace with optional emoji badge
fmgr ws rename Lab Experiments         # Rename workspace
fmgr ws badge Lab clear                # Set or clear workspace badge
fmgr ws rm Experiments                 # Delete workspace (guards last workspace)

fmgr bm                                # List active workspace bookmarks (bm list --json)
fmgr bm list --details                 # Include mark, color, label, and section (TSV or --json)
fmgr bm add .                          # Bookmark directory (file paths bookmark parent folder)
fmgr bm rm .                           # Remove bookmark
fmgr bm --ws 2 --json                  # Query another workspace without switching
fmgr bm add --ws Works --ws-exact --label "Acme API" ~/Projects/acme-api-service
fmgr bm add --ws Works --mark active --color purple ~/Projects/acme
fmgr bm rm --ws Works --mark active ~/Projects/acme   # Removes dot; keeps manual bookmarks
fmgr bm list --ws Works --section Active --json
fmgr bm add --ws Works --section Active ~/Projects/acme
fmgr bm rm --ws Works --section Active ~/Projects/acme

fmgr tabs --all --json                 # List open tabs (--all includes all workspaces)
fmgr tab pin | reset | close [index]   # Manage tabs
fmgr reopen                            # Reopen last closed tab
fmgr recent -n 10 --json               # List recent visited folders

fmgr current --json                    # Live GUI workspace, panes, and selection (exit 1 if not running)
fmgr diff [-r] dirA dirB --json        # Compare two folders (omit -r/--json for GUI Compare)
fmgr selection --null                  # Selected paths, NUL-delimited (alias: sel, -0, --json)

fmgr skill setup | status [--json] | show | remove
```

Errors exit `1` with a message on `stderr`. With `--json`, `stdout` also receives `{"error":"<message>"}`, so check the exit code before parsing. Invalid targets for `ws switch`, `rename`, `badge`, `rm`, and `bm --ws` are rejected before anything is sent to the running app.

`--ws` falls back to substring matching; pass `--ws-exact` to require the full name, badge, or index. `--label <text>` sets a short sidebar alias (`--label clear` removes it) without renaming the folder. Use `⇧⌥⌘C` to copy selected paths normalized from macOS NFD to NFC.

</details>

<details>
<summary><b>Keyboard shortcuts</b></summary>

| Action | Shortcut |
| --- | --- |
| Settings sheet (CLI, skill, signing, defaults) | `⌘,` |
| Omnibox / Quick Jump / Go to Folder | `⌘L` / `⌘K` or `⌘P` / `⇧⌘G` |
| Command Palette (all menu actions) / Visit history | `⇧⌘P` / `⌘Y` |
| Select latest changed / modified item | `⇧⌘J` |
| In-folder Find / Spotlight subfolder search (`tag:` supported) | `⌘F` / `⇧⌘F` |
| Quick Jump target (active / new tab / other pane) | `↩` / `⌘↩` / `⌥↩` |
| New window / Close window | `⌘N` / `⇧⌘W` |
| New tab / Close tab / Reopen closed tab | `⌘T` / `⌘W` / `⇧⌘T` |
| Switch tab (1–8 / last) / Prev or next tab | `⌘1`–`⌘8` / `⌘9` / `⇧⌘[`, `⇧⌘]` |
| Pin tab / Bookmark folder | `⌃⌘P` / `⌘D` |
| Toggle sidebar / Inspector / Hidden files | `⌃⌘S` / `⌥⌘I` / `⇧⌘.` |
| Reset layout proportions (`1:8:1` / `1:4:4:1`) | `⌃⌘0` |
| Fold sidecars & Office locks / Fold older versions | `⌃⌘M` / `⌃⌘V` |
| Toggle Stash shelf / Add selection to Stash | `⇧⌘B` / `⌘E` |
| New workspace / Switch workspace | `⌃⌘N` / `⌃⌥1`–`⌃⌥9` |
| Toggle dual pane / Focus left or right pane | `⌘\` / `⌃⌥←`, `⌃⌥→` |
| Copy / Move to other pane *(macOS may need `Fn+F5`/`Fn+F6`)* | `F5` / `F6` |
| Stop file transfer (mid-file when copying to another disk, otherwise after the current item) | `⌘.` |
| Compare panes / Differences only | `⌃⌘D` / `⌃⌥⌘D` |
| Sync Navigation (the other pane follows into or out of same-named folders) | `View` menu |
| List / Column / Grid view | `⌥⌘2` / `⌥⌘3` / `⌥⌘4` |
| Back / Forward / Enclosing folder / Reload | `⌘[` / `⌘]` / `⌘↑` / `⌘R` |
| Select All / Deselect All / Invert / By Pattern | `⌘A` / `⌥⌘A` / `⇧⌘I` / `⌥⌘F` |
| New folder / Rename or Batch Rename (`Rules \| Names`) / Trash | `⇧⌘N` / `F2` / `⌘⌫` |
| Copy / Paste / Move Item Here / Undo / Redo | `⌘C` / `⌘V` / `⌥⌘V` / `⌘Z` / `⇧⌘Z` |
| Quick Look / Prefix type-select | `Space` / Type letters |
| Calculate Folder Sizes (List view; `⌘R` stops and clears) | `View` menu |
| Copy Path / Copy Agent Paths (NFC) | `⌥⌘C` / `⇧⌥⌘C` |
| Open in Terminal / Reveal in Finder | `⌥⌘↩` / `⌥⌘R` |
| Send selection to terminal pane (`rex` / `tmux`) | `⌃⇧R` |
| Duplicate, New Folder with Selection, Compress, Extract Here, Tags, Share…, Open With, Copy Relative Path, Copy Filename Only, Show Original | `File` / context menu |

</details>

<details>
<summary><b>Archive safety & Finder tag notes</b></summary>

- **Extract Here** supports `.zip`, `.tar`, `.tar.gz`/`.tgz`, `.tar.bz2`/`.tbz2`, and `.tar.xz`/`.txz`. Before writing anything it verifies the real archive format, rejects paths escaping the destination (`..`, absolute paths), rejects symlinks/hardlinks/special files, enforces 10,000-entry and 2 GiB caps, strips non-inherited undeletable ACLs, and propagates `com.apple.quarantine` to every extracted item. Password-protected archives and `.app`/framework zips containing symlinks are rejected (open those in Finder).
- **Finder tags** write `com.apple.metadata:_kMDItemUserTags` and FinderInfo label colors directly so custom tag colors stay intact (unlike `NSURLTagNamesKey`). Local folders with >2,000 items load tags asynchronously after listing so large folders stay instant. Tags changed outside `fmgr` appear automatically in the open folder; press `⌘R` on network volumes.

</details>

<details>
<summary><b>Local code signing (keep folder permissions without Developer ID)</b></summary>

Official GitHub releases (`v1.0.1+`) are signed with Developer ID and notarized by Apple. Local source builds default to ad-hoc signing (`CODESIGN_ID=-`), so macOS ties folder permissions to the binary's `cdhash` and re-prompts after rebuilds. To keep permissions stable across local rebuilds ($0), create a self-signed Code Signing certificate named `fmgr Local` in your login keychain:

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

Then build with `CODESIGN_ID="fmgr Local" make install` and confirm `codesign -dr - /Applications/fmgr.app` prints `certificate leaf = H"..."`. If macOS still re-prompts, set **Keychain Access → `fmgr Local` → Trust → Code Signing → Always Trust**.

</details>

## Development

```sh
make test        # Swift Testing unit tests (handles Command Line Tools flags)
make line-check  # Enforce <= 300 lines per .swift file
make app         # Assemble and sign build/fmgr.app
make install     # Gracefully quit and replace /Applications/fmgr.app
make install-cli # Symlink ~/.local/bin/fmgr
```

See [AGENTS.md](AGENTS.md) for architecture and [BACKLOG.md](BACKLOG.md) for roadmap notes.

## License

MIT ([LICENSE](LICENSE)) · Zero third-party Swift packages · Zero bundled fonts · See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
