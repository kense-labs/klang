<a id="k-in-other-editors"></a>
# 编辑器、KStudio IDE 与 LSP 集成

K 编译器内置语言服务器（`k lsp`）与调试适配器（`k dap`），可在桌面 IDE 与主流终端编辑器中开箱使用。

<a id="kstudio-ide"></a>
## KStudio IDE（推荐）

**[KStudio](https://github.com/kense-labs/kstudio)** 是基于 Rust 与 GPUI 打造的原生 GPU 加速桌面 IDE，专为 **K 语言（`.k`）** 与 **KCL（`.kcl`）** 开发深度定制（零遥测，MIT 开源协议）。

### 下载与签名校验更新

- **macOS Apple Silicon**：前往 **[KStudio GitHub Releases](https://github.com/kense-labs/kstudio/releases/latest)** 下载经 Apple Developer ID 签名与公证的离线安装器（`KStudio-Installer-<version>-darwin-arm64.dmg`）。
- **安全自动升级**：安装后自动检测新版本，并在原地升级前完成 SHA-256 摘要与代码签名双重校验。

### 开箱即用的 K 与 KCL 开发能力

| 能力模块 | 开箱即用体验 |
|---|---|
| **K 语言服务器（`k lsp`）** | 自动发现 `PATH` 中的 `k`（也可通过 `klang.compilerPath` 指定）：实时诊断、类型与引用根悬停提示、跳转定义、查找引用、安全重命名、内嵌类型提示、语义高亮、泛型实例化 CodeLens 与保存自动 `k format` |
| **KCL（`k.kcl`）智能感知** | 内置 `.kcl` 语法高亮、清单模式实时诊断、字段补全、悬停文档、格式化与 `tasks { ... }` 大纲视图 |
| **一键构建与运行** | 内置命令面板快捷操作：**K: Check Program**、**K: Run with JIT**、**K: Build Executable** 及 `k test` |
| **源码级调试（`k dap`）** | 无缝对接 `k dap` 与 `k build --debug`（读取 `<exe>.debug.json` 布局映射），支持 `.k` 源码断点、单步执行、调用栈与变量检视 |
| **高效桌面工作台** | 预装 IntelliJ IDEA 快捷键方案、基于 `libghostty-vt` 的 GPU 终端、兼容 Open VSX 扩展生态与 13 种离线界面语言（含简体中文） |

### 推荐上手流程

```bash
k doctor                         # 1. 自检编译器、标准库、TinyCC JIT、C 工具链与 lldb-dap
k new myapp && cd myapp          # 2. 创建包含入口与测试的 K 项目
k test                           # 3. 在集成终端中确认测试全部通过
k build --debug main.k           # 4. 生成调试产物与 main.debug.json 供 k dap 断点调试
```

在 KStudio 中打开 `myapp/` 目录后，`.k` 与 `k.kcl` 的诊断、补全、运行与调试能力会自动激活。

<a id="other-editors"></a>
## VS Code、Neovim、Helix 与 Emacs

VS Code 提供了官方[扩展](vscode.md)会自动为你启动 `k lsp`。对于 Neovim、Helix 和 Emacs，只需如下配置即可。

以下所有配置片段都假定编译器位于 `PATH` 中并直接启动 `k lsp`；如果不在 `PATH` 中，请将 `k` 替换为可执行文件的完整路径。语言服务器查找标准库的方式与 `k check` 相同（`K_STDLIB`，或可执行文件附近的 `stdlib/` 目录）。对于不在源码检出目录中的编译器，请在命令中加上 `--stdlib` 及对应目录：`k lsp --stdlib /path/to/klang/stdlib`。

每个打开的文件都会连同它导入的文件一起，作为一个独立的程序进行分析。如果希望将某个模块作为导入它的程序的一部分进行检查（并在该模块中显示该程序的错误），请在客户端的初始化选项中以绝对路径指定该程序的入口文件：`{ "entryFiles": ["/path/to/project/main.k"] }`。下文的配置片段展示了这些选项应放在何处。

服务器的语义标记（semantic tokens）会根据名称解析到的目标（函数、类型、字段、变体、参数、变量）进行着色。它们不涵盖关键字、字符串或注释，而 TextMate 语法仅包含在 VS Code 扩展中（已支持 `using`、`errdefer`、`async`/`await`、`?.`/`??`、解构绑定、`.Variant` 简写以及无 `main` 顶层脚本的高亮）。

<a id="neovim"></a>
## Neovim

Neovim 0.11 及以上版本，在 `init.lua` 中配置：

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

在 Neovim 0.10 上，请改为根据文件类型启动：

```lua
vim.filetype.add({ extension = { k = 'klang' } })
vim.api.nvim_create_autocmd('FileType', {
  pattern = 'klang',
  callback = function(ev)
    vim.lsp.start({ name = 'klang', cmd = { 'k', 'lsp' }, root_dir = vim.fs.root(ev.buf, { '.git' }) })
  end,
})
```

默认情况下，Neovim 会显示诊断信息，支持悬停提示（`K`）、跳转到定义（`CTRL-]`）、查找引用（`grr`）、重命名（`grn`）、文档符号（`gO`）、签名帮助（插入模式下按 `CTRL-S`）、代码补全（`CTRL-X CTRL-O`，或通过 `vim.lsp.completion.enable` 实现输入时自动补全）以及语义高亮。内嵌提示（inlay hints）需要调用 `vim.lsp.inlay_hint.enable()`，代码折叠需要设置 `foldmethod=expr` 和 `foldexpr=v:lua.vim.lsp.foldexpr()`，代码透镜（code lenses）则需要调用 `vim.lsp.codelens.refresh()`（例如在 `BufEnter` 和 `InsertLeave` 事件中调用）。泛型函数上方的代码透镜会统计其实例化数量。若要通过 `vim.lsp.codelens.run()` 列出这些实例化，请为 Neovim 注册该命令并告知服务器客户端已支持它：

```lua
vim.lsp.commands['klang.showInstantiations'] = function(command)
  vim.ui.select(command.arguments[2], { prompt = 'Instantiations of ' .. command.arguments[1] }, function() end)
end
-- and in vim.lsp.config('klang', ...):
--   init_options = { commands = { 'klang.showInstantiations' } },
```

<a id="helix"></a>
## Helix

在 `languages.toml`（位于 Helix 的配置目录中，或项目内的 `.helix/` 目录下）中配置：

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

（`config` 即 Helix 作为初始化选项发送的内容。）

Helix 支持显示诊断信息、悬停提示（`space k`）、跳转到定义（`gd`）、查找引用（`gr`）、重命名（`space r`）、文档及工作区符号（`space s`、`space S`）、签名帮助、输入时自动补全，以及通过在 `config.toml` 的 `[editor.lsp]` 下设置 `display-inlay-hints = true` 启用内嵌提示。Helix 不支持语义标记、代码折叠或代码透镜。

语法高亮需要 Helix 25.07 或更高版本：与 Helix 25.01 不同，这些查询规则依赖于最后一个匹配的模式生效。请从 K 源码检出目录构建语法并安装 Helix 查询文件（请根据实际情况替换路径）：

```sh
hx --grammar build
mkdir -p ~/.config/helix/runtime/queries/klang
cp /absolute/path/to/klang/tree-sitter/queries/helix/*.scm \
    ~/.config/helix/runtime/queries/klang/
hx --health klang
```

生成的解析器已提交至版本库，因此构建时只需 C 编译器，无需 Node.js。这些查询还提供自动缩进以及函数/类/参数/注释文本对象。基于语法的符号（`tags.scm`）和彩虹括号（`rainbows.scm`）需要从 master 分支构建的 Helix；25.07.1 发行版不会读取这两个查询文件。若要在 master 版本上使用基于语法的符号，请一并安装共享的 tags 查询文件：

```sh
cp /absolute/path/to/klang/tree-sitter/queries/tags.scm \
    ~/.config/helix/runtime/queries/klang/
```

安装或更新语法和查询文件后请重启 Helix；拉取较新的 K 源码更新时，请同步更新这两者。

<a id="emacs"></a>
## Emacs

使用 Eglot（自 Emacs 29 起内置），在 `init.el` 中配置：

```commonlisp
(define-derived-mode klang-mode prog-mode "K"
  (setq-local comment-start "// "))
(add-to-list 'auto-mode-alist '("\\.k\\'" . klang-mode))
(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs '(klang-mode "k" "lsp")))
(add-hook 'klang-mode-hook #'eglot-ensure)
```

如需指定入口文件，服务器程序配置可在命令后附带选项：`'(klang-mode "k" "lsp" :initializationOptions (:entryFiles ["/path/to/project/main.k"]))`。

Eglot 通过 Flymake 显示诊断信息，在 ElDoc 中显示悬停提示和签名帮助，支持跳转到定义（`M-.`）、查找引用（`M-?`）、重命名（`eglot-rename`）、在 Imenu 中显示文档符号、工作区符号（`xref-find-apropos`）、代码补全（`completion-at-point`）以及内嵌提示；来自 GNU ELPA 的最新版 Eglot 还支持使用语义标记进行高亮（`eglot-semantic-tokens-mode`）。Eglot 不支持代码折叠或代码透镜。

<a id="formatting"></a>
## 格式化

`k format` 会按标准排版格式重写文件：包括缩进、词元（token）之间的空格、空行和尾随逗号，同时保留原有的换行位置。与 gofmt 类似，连续一组声明（连续的 `const`、结构体的字段）中的类型和 `=` 会按列对齐。它接受文件和目录作为参数（目录代表其下的 `.k` 文件）；如果不传参数或传入 `-`，则将标准输入格式化后输出到标准输出。无法解析的文件将保持原样不变并打印错误，同时以状态码 2 退出；`k format --check` 不会写入任何内容，而是列出尚未格式化的文件并以状态码 1 退出，适用于 CI 步骤或提交钩子（commit hook）。

语言服务器同样支持格式化（`textDocument/formatting`），它针对编辑器中的文本而非磁盘上的文件进行操作，且仅修改发生变化的行，从而保留其他行上的光标和标记。无法解析的文档不会收到任何编辑；其诊断信息会说明原因。

在 Neovim 中，可通过 `vim.lsp.buf.format()` 进行格式化；若要在保存时自动格式化，可在上述配置中添加：

```lua
vim.api.nvim_create_autocmd('BufWritePre', {
  pattern = '*.k',
  callback = function() vim.lsp.buf.format() end,
})
```

在 Helix 中，可通过 `:format` 进行格式化，在上述 `[[language]]` 条目中设置 `auto-format = true` 即可在保存时自动格式化。

在 Emacs 中，可通过 `eglot-format-buffer` 进行格式化；若要在保存时自动格式化，可添加：

```commonlisp
(add-hook 'klang-mode-hook
          (lambda () (add-hook 'before-save-hook #'eglot-format-buffer nil t)))
```

如果不使用语言服务器，编辑器也可以改用针对缓冲区运行 `k format -`：例如在 Neovim 中配合 [conform.nvim](https://github.com/stevearc/conform.nvim) 使用：

```lua
require('conform').setup({
  formatters = { klang = { command = 'k', args = { 'format', '-' }, stdin = true } },
  formatters_by_ft = { klang = { 'klang' } },
  format_on_save = { timeout_ms = 2000 },
})
```

或者在 Helix 的 `[[language]]` 条目中配置 `formatter = { command = "k", args = ["format", "-"] }`。

<a id="debugging"></a>
## 调试

`k dap` 基于 `lldb-dap` 在标准输入/输出上实现了调试适配器协议（DAP），并读取 `k build --debug` 生成的 `<exe>.debug.json` 布局映射：

- **VS Code**：选择 **K: Debug** 启动配置（`"type": "klang"`、`"request": "launch"`、`"program": "${file}"`），即可自动以 `--debug` 构建并在 `.k` 文件中设置断点、查看 K 调用栈、作用域内的局部/全局变量、解码后的 K 值（字符串、数组、结构体、ADT、可选值与引用）、监视/悬停表达式求值，并在运行时检查失败时自动暂停。设置 `"noDebug": true`（**K: Run with JIT**）仍可通过 JIT 快速在终端中运行。
- **Neovim / Helix / Emacs**：在任意 DAP 客户端（如 `nvim-dap`、`dap-mode`）中将适配器命令配置为 `["k", "dap"]`，并在启动配置中传入 `program = "/path/to/main.k"`。运行 `k dap --probe` 可确认系统已找到 `lldb-dap`（或通过 `K_LLDB_DAP` 指定路径）。

由于 `k build --debug` 会开启调试符号、生成指向 `.k` 源码的 `#line` 映射、保留局部变量并默认使用 `-O0`，你也可以直接配合原生调试器（LLDB、GDB 或 Visual Studio / `cppvsdbg`）使用：

```sh
k build --debug -o build/app main.k
lldb -o "settings set target.process.thread.step-avoid-regexp ^k_" \
     -o "b main.k:12" -o run ./build/app
```
