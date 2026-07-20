# SymNote

![SymNote](./assets/image.png)

SymNote is a local-first desktop notebook for [Symbit](https://github.com/CAIMEOX/symbit). It combines a
chat-style notebook list with a continuous mathematical document, native
MoonBit commands, and local Markdown/KaTeX rendering.

## Current Capabilities

- Multiple titled notebooks with search and pinning.
- Continuous, number-free Math and Markdown blocks.
- A compact bottom input dock that stays visible while history scrolls.
- Native expression simplification through Symbit.
- Block editing, re-evaluation, and confirmed deletion.
- Markdown headings, lists, links, code, tables, and inline/display LaTeX.
- Configurable relaxed syntax, implicit multiplication, and caret powers.
- Plain, LaTeX, and structural result views.
- Local autosave, atomic notebook files, recovery backups, import, and export.
- Light, dark, system, density, and math-size preferences.
- A responsive notebook drawer for narrow windows.
- Locally bundled Lucide controls with tooltips for icon-only commands.

The current evaluator intentionally exposes one complete operation,
`Simplify`. Factor, solve, calculus, and plotting should be added as typed
operations rather than simulated in the frontend.

## Architecture

| Package | Responsibility |
| --- | --- |
| `domain` | Versioned settings, notebook, cell, result, and backup models |
| `storage` | Native local repository, atomic writes, recovery, import/export |
| `commands` | Typed Proton command extension |
| `frontend` | Rabbita state machine, command bridge, and views |
| `cmd/main` | Native Proton window and bundled asset entry point |
| root package | Symbit parsing, simplification, printing, and LaTeX |

Markdown-it, KaTeX, the selected Lucide icons, and the generated MoonBit
JavaScript are assembled into `app/bundle.html`. The bundle is self-contained
because Proton's native asset proxy currently serves only the entry asset
reliably. Third-party files are not vendored: `npm install` provides them and
`npm run build` writes the ignored `app/generated/` and `app/bundle.html`
artifacts locally.

## Setup

From the Moon workspace root, install Proton's CLI and prepare CEF once:

```bash
moon install justjavac/proton_cli@0.1.5
$HOME/.moon/bin/proton_cli cef setup
```

Install the frontend dependency and build the native bundle:

```bash
cd symnote
npm install
PATH=$HOME/miniconda3/bin:$PATH npm run build
```

## Run

Run from the workspace root with the native environment used throughout this
project:

```bash
MOON_CC=clang \
PATH=$HOME/miniconda3/bin:$PATH \
LIBRARY_PATH=$HOME/miniconda3/lib \
DYLD_LIBRARY_PATH=$HOME/miniconda3/lib \
moon -C symnote run cmd/main --target native
```

## Notebook Exchange

Use the import icon at the top of the notebook sidebar to open a
`.symnote.json`, `.md`, or `.markdown` file. Every import creates a new
notebook; it never overwrites the notebook currently open. Native SymNote
files preserve the title, block types, source, and results while receiving
fresh local notebook and block IDs. The imported copy starts unpinned and
unarchived. For Markdown files, the first H1 becomes the notebook title and the
remaining document becomes a Markdown block. If no H1 is present, the filename
supplies the title and the document is preserved.

The notebook menu exports either the native `.symnote.json` format or readable
Markdown. Full workspace backup and restore remain in **Settings > Storage**;
restoring a workspace backup replaces the local workspace rather than adding a
single notebook.

## Verify

```bash
cd symnote

MOON_CC=clang \
PATH=$HOME/miniconda3/bin:$PATH \
LIBRARY_PATH=$HOME/miniconda3/lib \
DYLD_LIBRARY_PATH=$HOME/miniconda3/lib \
moon test . domain storage --target native --warn-list -20

PATH=$HOME/miniconda3/bin:$PATH npm run verify:window
PATH=$HOME/miniconda3/bin:$PATH npm run verify:window -- --smoke
PATH=$HOME/miniconda3/bin:$PATH npm run verify:window -- --mobile
```

The window verifier connects to Proton's local DevTools endpoint and checks the
mounted application, Markdown/KaTeX output, runtime errors, overflow, and core
notebook interactions. The mutating `--blocks` flow creates, edits, and deletes
Math and Markdown blocks through the real window controls. Run the app with a
temporary data root, then invoke the verifier with its isolation guard:

```bash
QA_ROOT="$(mktemp -d /tmp/symnote-window-test.XXXXXX)"
printf 'symnote-window-verifier\n' > "$QA_ROOT/.symnote-verifier-root"

SYMNOTE_DATA_DIR="$QA_ROOT" \
MOON_CC=clang \
PATH=$HOME/miniconda3/bin:$PATH \
LIBRARY_PATH=$HOME/miniconda3/lib \
DYLD_LIBRARY_PATH=$HOME/miniconda3/lib \
moon run cmd/main --target native &

SYMNOTE_BLOCKS_ISOLATED=1 \
SYMNOTE_BLOCKS_ROOT="$QA_ROOT" \
PATH=$HOME/miniconda3/bin:$PATH \
npm run verify:window -- --blocks
```

The verifier canonicalizes both paths, requires the exact marker above, and
refuses to mutate anything except a single empty notebook under that temporary
root.

## Local Data

By default, macOS data lives under:

```text
~/Library/Application Support/SymNote
```

Set `SYMNOTE_DATA_DIR` to use another directory. Existing installations also
recognize the legacy `SYMG_UI_DATA_DIR` override and `SymGUI` data directory.
The repository stores
`settings.json`, `notebooks/index.json`, one JSON file per notebook, recovery
`.bak` files, and exported workspace snapshots.
