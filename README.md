# nvim-config

My personal Neovim configuration, built around [lazy.nvim](https://github.com/folke/lazy.nvim),
Neovim's built-in LSP client, and treesitter.
It is tuned for scientific computing (Julia, C/C++, Python) and technical writing (LaTeX, Typst,
Markdown, Quarto), with the Kitty terminal as the main front end.

> This is a personal config, not a distribution. Feel free to borrow pieces from it. Some modules
> assume my machines (Kitty, fcitx5, Wayland clipboard, Julia environments under `~/.julia`).

## Highlights

- **Native LSP, no nvim-lspconfig.** Each server is a plain table in `lsp/<name>.lua`. Per-machine
  overrides go in `after/lsp/<name>.lua`, and `lua/config/lsp.lua` enables them with
  `vim.lsp.enable`. Configured servers: `julials` / `jetls`, `clangd`, `pyright`, `lua_ls`,
  `texlab`, `tinymist`, `marksman`, and `stylua --lsp`.
- **Julia first.**
  - `julials` gets its environment from the project's `Manifest.toml` and prefers a prebuilt sysimage.
  - REPL integration through vim-slime (Kitty or a Neovim terminal).
  - `:JuliaStackOpen` and `gF` jump into stacktraces, and `:Make` fills quickfix from Julia errors.
  - GNU Global / ctags fallbacks for `grr` when the LSP is not running.
  - Treesitter-based text objects and helpers, e.g. `dsk` deletes a surrounding `begin`/`let` block.
- **Unicode input without a completion popup.**
  - LuaSnip autosnippets turn `\alpha`, `\nabla`, `\Rightarrow`, … into `α`, `∇`, `⇒` as you type.
  - A trimmed copy of julia-vim's LaTeX-to-Unicode (`autoload/LaTeXtoUnicode.vim`) gives the same
    `\delta<Tab>` behavior as the Julia REPL, even without an LSP.
- **Completion that stays out of the way.**
  - [blink.cmp](https://github.com/saghen/blink.cmp) fed by LSP, LuaSnip, paths and lazydev.
  - Number keys (`<A-1>` … `<A-0>`) pick a menu item.
  - `<leader>t<Space>` toggles automatic popup at runtime. With it off, open the menu on demand with `<C-Space>`.
  - Optional AI ghost text (minuet-ai, DeepSeek FIM) on its own key, kept separate from `<Tab>`.
- **Writing.**
  - LaTeX: VimTeX, a large LuaSnip snippet set, `tex-fmt`.
  - Typst: `tinymist` and `typst-preview.nvim`, plus `#wikilink` completion.
  - Markdown and Quarto: render-markdown, quarto-nvim, prettier, browser preview, `:FixMath`.
- **Git.**
  - fugitive, gitsigns and flog.
  - Helpers to diff or edit a file's previous revision (`:GdiffPrev`, `:GeditPrev`, …).
  - `:DiffRemote` and an LLM-written commit message command (`:GptCommit`).
- **Kitty integration.** `<C-i>` and `<Tab>` are separate keys, and kitty-scrollback.nvim is set up.
  You can send text to a Claude Code / Codex session running in another Kitty window, or copy an
  `@file:line` reference for it.
- **Two profiles.** Heavy plugins (AI, LaTeX/Typst/Quarto, thesaurus, …) load only when `NVIM_FULL`
  is set in the environment, so the same repo stays lean on servers and containers.

## Layout

```
init.lua                 → require 'config' → require 'lazy_nvim'
lua/config/              globals, options, commands, autocmds, templates, keymaps, lsp (load in that order)
lua/plugins/             one lazy.nvim spec per plugin (auto-imported)
lua/junyi/, lua/custom/  personal modules, required on demand
lua/util/                shared helpers (clipboard/OSC 52, quickfix, treesitter, git merge, ...)
lsp/, after/lsp/         native LSP server configs and per-machine overrides
ftplugin/, after/ftplugin/  per-filetype settings
luasnippets/             LuaSnip snippets (Julia, LaTeX, Typst, Markdown, C/C++, ...)
templates/               skeleton files for new buffers (C, Makefile, CMake, LaTeX, Python, ...)
doc/                     notes on tricky internals (LuaSnip conditions, Julia LSP env, tabline, ...)
bin/                     standalone scripts Neovim does not load
```

## Keys

- `<leader>` is `,` and `<localleader>` is `<Space>`. In normal mode `<Tab>` is a second leader.
- which-key groups: `<leader>f` find, `<leader>t` toggle, `<leader>h` git hunk.
- In insert mode, `<Tab>` expands or jumps LuaSnip snippets and inserts a literal tab otherwise.

## Install

```sh
git clone https://github.com/junyixu/nvim-config ~/.config/nvim
nvim   # lazy.nvim bootstraps itself and installs the pinned plugins from lazy-lock.json
```

Developed against Neovim 0.12. Optional external tools: language servers for the languages you
use, `stylua`, `prettier`, `tex-fmt`, `shellcheck`, `ripgrep`, GNU Global, and a Nerd Font.
Set `NVIM_FULL=1` to load the full plugin set.
