-- gO: 通过 snacks picker 跳转 typst 标题 (tinymist 文档符号)
vim.keymap.set('n', 'gO', function()
  require('snacks').picker.lsp_symbols {
    layout = 'dropdown',
    tree = true,
  }
end, { buffer = 0, desc = 'Typst headings (snacks)' })

-- gP: 基于 ripgrep 扫描标题行, 不依赖 LSP 索引, 天然跨 #include 文件
-- (原打算用 gH, 但 gitsigns.lua 的全局 gHH/gHgh reset_hunk 会抢前缀, 改用 gP 避免冲突)
vim.keymap.set('n', 'gP', function()
  require('snacks').picker.grep {
    regex = true,
    live = false,
    glob = '*.typ',
    search = [[^\s*=+\s]],
    title = 'Typst Headings (rg)',
  }
end, { buffer = 0, desc = 'Typst headings across files (rg)' })

local tw = require 'junyi/typst_watch'

vim.api.nvim_buf_create_user_command(0, 'TypstWatch', tw.start, {})
vim.api.nvim_buf_create_user_command(0, 'TypstWatchStop', tw.stop, {})
vim.api.nvim_buf_create_user_command(0, 'TypstWatchToggle', tw.toggle, {})
vim.api.nvim_buf_create_user_command(0, 'TypstLog', tw.open_log, {})

vim.keymap.set('n', '<leader>tw', tw.toggle, { buffer = true, desc = 'Typst: toggle watch + zathura' })

local tb = require 'junyi/typst_browse'

vim.api.nvim_buf_create_user_command(0, 'TypstBrowse', tb.start, { bang = true })
vim.api.nvim_buf_create_user_command(0, 'TypstBrowseSync', tb.sync, {})
vim.api.nvim_buf_create_user_command(0, 'TypstBrowseStop', tb.stop, {})

vim.keymap.set('n', '<localleader>o', tb.sync, { buffer = true, desc = 'Typst: sync browser preview to cursor' })

vim.keymap.set('n', '<localleader>l', function()
  require('junyi/blog_lang').toggle()
end, { buffer = true, desc = 'Blog: toggle zh/en note' })

-- 固定在窗口角落的公式预览, 边改边刷新 (<localleader>p 是跟着光标的一次性预览)
vim.keymap.set('n', '<localleader>tp', function()
  require('junyi/typst_math_preview').toggle()
end, { buffer = true, desc = 'Typst: toggle pinned math preview' })

-- a$ / i$: mini.ai 默认只按字符配对相邻的两个 $, 分不清开头和结尾, 这里改用 treesitter 的 math 节点
local math_spec = require('mini.ai').gen_spec.treesitter { a = '@math.outer', i = '@math.inner' }

-- 光标在公式内、但不在正文上 (两端的 $ 或内侧空格) 时, 返回该公式正文的区域, 避免 i$ 选到下一个公式
local function inner_math_at_edge(parser)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  -- 不用 get_node(): 它按零宽位置查找, 光标在开头的 $ 上时会落到左边相邻的节点
  local node = parser:named_node_for_range { row, col, row, col + 1 }
  while node and node:type() ~= 'math' do
    node = node:parent()
  end
  if not node then
    return
  end

  local formula = node:named_child(0)
  if not formula then -- 空公式 $ $: 没有 to 表示空区域, ci$ 在开头的 $ 之后插入
    local srow, scol = node:start()
    return { from = { line = srow + 1, col = scol + 2 } }
  end

  if vim.treesitter.is_in_node_range(formula, row, col) then
    return
  end
  local srow, scol, erow, ecol = formula:range()
  return { from = { line = srow + 1, col = scol + 1 }, to = { line = erow + 1, col = ecol } }
end

vim.b.miniai_config = {
  custom_textobjects = {
    ['$'] = function(ai_type, ...)
      local parser = assert(vim.treesitter.get_parser(0, 'typst'))
      parser:parse() -- mini.ai 只读已有的语法树, 不会自己解析
      return ai_type == 'i' and inner_math_at_edge(parser) or math_spec(ai_type, ...)
    end,
  },
}
