-- ~/.config/nvim/lsp/tinymist.lua (Neovim 0.11+ 原生 LSP 配置约定)
return {
  cmd = { 'tinymist' },
  filetypes = { 'typst' },
  root_markers = { 'typst.toml', '.git' },
  settings = {
    formatterMode = 'typstyle', -- 或 'typstfmt'
    formatterPrintWidth = 100,
    exportPdf = 'never', -- 'onType' / 'onSave' / 'onDocumentHasTitle' / 'never'
    semanticTokens = 'enable',
    compileStatus = 'enable', -- junyi.typst_browse 靠它得知新文件已编译完，再滚动预览
    preview = {
      browsing = {
        args = { '--data-plane-host=127.0.0.1:0', '--invert-colors=auto', '--no-open' },
      },
    },
  },
}
