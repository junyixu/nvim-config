vim.keymap.set('i', '<CR>', function()
  local ok, mod = pcall(require, 'custom.markdown_smart_cr')
  if not ok then
    return vim.api.nvim_replace_termcodes('<CR>', true, false, true)
  end
  return mod.smart_cr()
end, { expr = true, buffer = true, silent = true })

-- [[ ]] : 交还给全局 textobjects 映射 (lua/plugins/textobjs.lua)
-- Neovim 0.12 的 runtime/ftplugin/markdown.lua 无视 g:no_plugin_maps，无条件设了 buffer-local 的
-- n 模式 [[ / ]]，内部调用 vim.treesitter._headings.jump()。该函数只用 nvim_win_set_cursor()
-- 移动光标，跳转前不写 jumplist，导致按 <C-O> 回不到原位置。
-- 删掉这两个 buffer-local 映射后，n 模式会落回 textobjs.lua 的 '[[' (goto_previous_start)，
-- 它开启了 move.set_jumps，跳转前会执行 normal! m'，<C-O> 可以正常返回；
-- 同时 n/x/o 三种模式统一，配合 after/queries/markdown/textobjects.scm 的 (section) @class.outer，
-- 移动单位变为「标题 + 正文」的整个 section。
-- x / o 模式未被内置 ftplugin 映射，本来就落在 textobjs.lua，无需处理。
pcall(vim.keymap.del, 'n', '[[', { buffer = 0 })
pcall(vim.keymap.del, 'n', ']]', { buffer = 0 })

-- gO: 通过 snacks picker 跳转 markdown 标题
-- 放 after/ftplugin 以覆盖 Neovim 内置 runtime/ftplugin/markdown.lua 的 gO (treesitter._headings.show_toc)
vim.keymap.set('n', 'gO', function()
  require('snacks').picker.lsp_symbols {
    layout = 'dropdown',
    tree = true,
  }
end, { buffer = 0, desc = 'Markdown headings (snacks)' })

-- gf: 光标在 [[wikilink]] 上时跳转，目标不存在则自动创建对应 .md；其余情况回退到 util.gf (先解码 %20 再走内置 gf)
if vim.bo.buftype == '' then
  vim.keymap.set('n', 'gf', function()
    if not require('junyi.markdown_wikilink').follow() then
      require('util.gf').gf()
    end
  end, { buffer = 0, desc = 'Follow or create [[wikilink]] (fallback %20-aware gf)' })

  -- <localleader>o: 在 Obsidian 中打开当前笔记并滚动到光标行，见 lua/junyi/obsidian_open.lua
  vim.keymap.set('n', '<localleader>o', function()
    require('junyi.obsidian_open').open()
  end, { buffer = 0, desc = 'Open in Obsidian at cursor line' })
end
