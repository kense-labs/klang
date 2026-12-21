# Editors, KStudio IDE, and LSP

The compiler is its own language server (`k lsp`) and debug adapter (`k dap`),
so K works across desktop IDEs and terminal editors alike.

## KStudio IDE (Recommended)

**[KStudio](https://github.com/kense-labs/kstudio)** is a native GPU-accelerated desktop IDE built with Rust & GPUI for first-class **K (`.k`)** and **KCL (`.kcl`)** development (zero telemetry, MIT-licensed).

### Download & Verified Updates

- **macOS Apple Silicon**: Download the Developer ID–signed and Apple-notarized offline installer (`KStudio-Installer-<version>-darwin-arm64.dmg`) from **[KStudio GitHub Releases](https://github.com/kense-labs/kstudio/releases/latest)**.
- **Automatic Updates**: Once installed, KStudio checks for updates automatically with SHA-256 checksum and code-signature verification before applying in-place upgrades.

### Built-In K & KCL Capabilities

| Capability | What works out of the box |
|---|---|
| **K Language Server (`k lsp`)** | Auto-discovers `k` on `PATH` (or via `klang.compilerPath`): live diagnostics, hover types & lifetime roots, go-to-definition, find references, rename, inlay hints, semantic tokens, generic instantiation code lenses, and `k format` on save |
| **KCL (`k.kcl`) IntelliSense** | Native `.kcl` syntax highlighting, schema diagnostics, completions, hover docs, formatting, and document outline for manifests and `tasks { ... }` |
| **One-Click Commands** | Command palette actions for **K: Check Program**, **K: Run with JIT**, **K: Build Executable**, and `k test` |
| **Source-Level Debugging (`k dap`)** | Integrates with `k dap` + `k build --debug` (`<exe>.debug.json` layout map) for `.k` breakpoints, stepping, call stacks, and variable inspection |
| **Productive Workspace** | Familiar IntelliJ IDEA keybindings, integrated GPU terminal (`libghostty-vt`), Open VSX extension compatibility, and 13 offline display languages |

### Recommended Setup Flow

```bash
k doctor                         # 1. verify k, stdlib, TinyCC JIT, C toolchain & lldb-dap
k new myapp && cd myapp          # 2. scaffold a K project with starter tests
k test                           # 3. confirm tests pass in the integrated terminal
k build --debug main.k           # 4. generate debug binary + main.debug.json for k dap
```

Open `myapp/` in KStudio: `.k` and `k.kcl` diagnostics, completions, and run/debug commands activate automatically.

## VS Code, Neovim, Helix, and Emacs

VS Code has an [extension](../vscode/README.md) that starts `k lsp` for you.
For Neovim, Helix and Emacs, the configuration below is all that is needed.

Every snippet starts `k lsp` assuming the compiler is on PATH; if it
is not, replace `k` with the executable's full path. The server finds
the standard library the way `k check` does (`K_STDLIB`, or the
`stdlib/` directory near the executable). For a compiler that is not in
its source checkout, add `--stdlib` and the directory to the command:
`k lsp --stdlib /path/to/klang/stdlib`.

Each open file is analyzed as a program of its own, with the files it
imports. To have a module checked as part of the program that imports it
(and the errors of that program shown in it), name the program's entry
file in the client's initialization options, as an absolute path:
`{ "entryFiles": ["/path/to/project/main.k"] }`. The snippets show
where these options go.

The server's semantic tokens color names by what they resolve to
(functions, types, fields, variants, parameters, variables). They do not
cover keywords, strings or comments, and the TextMate grammar is only part
of the VS Code extension (including highlighting for `using`, `errdefer`,
`async`/`await`, `?.`/`??`, destructuring, `.Variant` shorthand, and mainless
top-level files).

## Neovim

Neovim 0.11 or later, in `init.lua`:

```lua
vim.filetype.add({ extension = { k = 'klang' } })
vim.lsp.config('klang', {
  cmd = { 'k', 'lsp' },
  filetypes = { 'klang' },
  root_markers = { '.git' },
  -- init_options = { entryFiles = { '/path/to/project/main.k' } },
})
vim.lsp.enable('klang')
```

On Neovim 0.10, start it from the filetype instead:

```lua
vim.filetype.add({ extension = { k = 'klang' } })
vim.api.nvim_create_autocmd('FileType', {
  pattern = 'klang',
  callback = function(ev)
    vim.lsp.start({ name = 'klang', cmd = { 'k', 'lsp' }, root_dir = vim.fs.root(ev.buf, { '.git' }) })
  end,
})
```

By default, Neovim shows diagnostics, hover (`K`), go to definition
(`CTRL-]`), references (`grr`), rename (`grn`), document symbols (`gO`),
signature help (`CTRL-S` in Insert mode), completion (`CTRL-X CTRL-O`, or
as you type with `vim.lsp.completion.enable`) and semantic highlighting.
Inlay hints need `vim.lsp.inlay_hint.enable()`, folding needs
`foldmethod=expr` and `foldexpr=v:lua.vim.lsp.foldexpr()`, and code lenses
need `vim.lsp.codelens.refresh()` (called on `BufEnter` and `InsertLeave`,
for example). The lenses above generic functions count their
instantiations. To list the instantiations with `vim.lsp.codelens.run()`,
give Neovim the command and tell the server that the client has it:

```lua
vim.lsp.commands['klang.showInstantiations'] = function(command)
  vim.ui.select(command.arguments[2], { prompt = 'Instantiations of ' .. command.arguments[1] }, function() end)
end
-- and in vim.lsp.config('klang', ...):
--   init_options = { commands = { 'klang.showInstantiations' } },
```

## Helix

In `languages.toml` (in Helix's configuration directory, or `.helix/` in
the project):

```toml
[language-server.klang]
command = "k"
args = ["lsp"]
# config = { entryFiles = ["/path/to/project/main.k"] }

[[language]]
name = "klang"
scope = "source.klang"
file-types = ["k"]
roots = [".git"]
comment-token = "//"
block-comment-tokens = { start = "/*", end = "*/" }
indent = { tab-width = 4, unit = "    " }
language-servers = ["klang"]

[[grammar]]
name = "klang"
source = { path = "/absolute/path/to/klang/tree-sitter" }
```

(`config` is what Helix sends as the initialization options.)

Helix shows diagnostics, hover (`space k`), go to definition (`gd`),
references (`gr`), rename (`space r`), document and workspace symbols
(`space s`, `space S`), signature help and completion as you type, and
inlay hints with `display-inlay-hints = true` under `[editor.lsp]` in
`config.toml`. Helix has no semantic tokens, folding or code lenses.

Syntax highlighting requires Helix 25.07 or newer: these queries rely on
the last matching pattern winning, unlike Helix 25.01. Build the grammar
from a K checkout and install the Helix queries (replace the paths as
appropriate):

```sh
hx --grammar build
mkdir -p ~/.config/helix/runtime/queries/klang
cp /absolute/path/to/klang/tree-sitter/queries/helix/*.scm \
    ~/.config/helix/runtime/queries/klang/
hx --health klang
```

The generated parser is checked in, so building it requires a C compiler but
not Node.js. The queries also provide indentation and function/class/parameter/
comment text objects. Syntax-based symbols (`tags.scm`) and rainbow brackets
(`rainbows.scm`) require Helix built from master; the 25.07.1 release reads
neither query. For syntax-based symbols on master, also install the shared
tags query:

```sh
cp /absolute/path/to/klang/tree-sitter/queries/tags.scm \
    ~/.config/helix/runtime/queries/klang/
```

Restart Helix after installing or updating the grammar and queries; update
them together when pulling a newer K checkout.

## Emacs

With Eglot (built in since Emacs 29), in `init.el`:

```commonlisp
(define-derived-mode klang-mode prog-mode "K"
  (setq-local comment-start "// "))
(add-to-list 'auto-mode-alist '("\\.k\\'" . klang-mode))
(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs '(klang-mode "k" "lsp")))
(add-hook 'klang-mode-hook #'eglot-ensure)
```

For entry files, the server program takes the options after the command:
`'(klang-mode "k" "lsp" :initializationOptions (:entryFiles ["/path/to/project/main.k"]))`.

Eglot shows diagnostics through Flymake, hover and signature help in
ElDoc, go to definition (`M-.`), references (`M-?`), rename
(`eglot-rename`), document symbols in Imenu, workspace symbols
(`xref-find-apropos`), completion (`completion-at-point`) and inlay hints;
the newest Eglot, from GNU ELPA, highlights with semantic tokens too
(`eglot-semantic-tokens-mode`). Eglot has no folding or code lenses.

## Formatting

`k format` rewrites files in the standard layout: indentation, the
spaces between tokens, blank lines and trailing commas, with the line
breaks left where they are. As with gofmt, the types and `=`s of a run of
declarations (consecutive `const`s, a struct's fields) line up in columns. It takes files and directories (a directory
stands for the `.k` files under it), and with none, or `-`, formats
standard input to standard output. A file that does not parse is left as
it is and its errors printed, with exit status 2; `k format --check`
writes nothing and lists the files that are not formatted, with exit
status 1, for a CI step or a commit hook.

The language server formats too (`textDocument/formatting`), the editor's
text rather than the file on disk, with edits to the lines that change
only, so the cursor and marks on the others stay. A document that does not
parse gets no edits; its diagnostics say why.

In Neovim, `vim.lsp.buf.format()` formats; to format on save, in the
configuration above:

```lua
vim.api.nvim_create_autocmd('BufWritePre', {
  pattern = '*.k',
  callback = function() vim.lsp.buf.format() end,
})
```

In Helix, `:format` formats, and `auto-format = true` in the `[[language]]`
entry above formats on save.

In Emacs, `eglot-format-buffer` formats; to format on save:

```commonlisp
(add-hook 'klang-mode-hook
          (lambda () (add-hook 'before-save-hook #'eglot-format-buffer nil t)))
```

Without the language server, an editor can run `k format -` on the
buffer instead: with [conform.nvim](https://github.com/stevearc/conform.nvim)
in Neovim, say,

```lua
require('conform').setup({
  formatters = { klang = { command = 'k', args = { 'format', '-' }, stdin = true } },
  formatters_by_ft = { klang = { 'klang' } },
  format_on_save = { timeout_ms = 2000 },
})
```

or `formatter = { command = "k", args = ["format", "-"] }` in Helix's
`[[language]]` entry.

## Debugging

`k dap` implements the Debug Adapter Protocol on stdin/stdout over `lldb-dap`,
reading the `<exe>.debug.json` layout map emitted by `k build --debug`:

- **VS Code**: Select the **K: Debug** launch configuration (`"type": "klang"`,
  `"request": "launch"`, `"program": "${file}"`) to build with `--debug` and
  debug directly in `.k` files with K frames, scoped locals/globals, decoded K
  values (strings, arrays, structs, ADTs, optionals/refs), watch/hover paths,
  and automatic pauses on failed K checks. Keep `"noDebug": true` (**K: Run
  with JIT**) for fast terminal runs.
- **Neovim / Helix / Emacs**: Point any DAP client (`nvim-dap`, `dap-mode`,
  etc.) at `["k", "dap"]` and pass `program = "/path/to/main.k"`. Run
  `k dap --probe` to verify `lldb-dap` is available (or set `K_LLDB_DAP`).

`k build --debug` also works directly with native debuggers (LLDB, GDB, or
Visual Studio / `cppvsdbg`) because it emits `#line` mappings back to `.k`
source lines, keeps locals, and defaults K's inliner to `-O0`:

```sh
k build --debug -o build/app main.k
lldb -o "settings set target.process.thread.step-avoid-regexp ^k_" \
     -o "b main.k:12" -o run ./build/app
```
