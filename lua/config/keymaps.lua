-- Keymaps configuration
-- See `:help vim.keymap.set()`

-- Helper function for normal mode keymaps (nnoremap equivalent)
local function nnoremap(lhs, rhs, opts)
  local defaults = { noremap = true, silent = true }
  local options = vim.tbl_extend('force', defaults, opts or {})
  vim.keymap.set('n', lhs, rhs, options)
end

-- Helper function for normal mode keymaps (nnoremap equivalent)
local function tnoremap(lhs, rhs, opts)
  local defaults = { noremap = true, silent = true }
  local options = vim.tbl_extend('force', defaults, opts or {})
  vim.keymap.set('t', lhs, rhs, options)
end

local function nmap(lhs, rhs, opts)
  local defaults = { noremap = false, silent = true }
  local options = vim.tbl_extend('force', defaults, opts or {})
  vim.keymap.set('n', lhs, rhs, options)
end

-- Helper function for visual mode keymaps (vnoremap equivalent)
local function vnoremap(lhs, rhs, opts)
  local defaults = { noremap = true, silent = true }
  local options = vim.tbl_extend('force', defaults, opts or {})
  vim.keymap.set('v', lhs, rhs, options)
end

local function vmap(lhs, rhs, opts)
  local defaults = { noremap = false, silent = true }
  local options = vim.tbl_extend('force', defaults, opts or {})
  vim.keymap.set('v', lhs, rhs, options)
end

--  See `:help hlsearch`
nnoremap('<Esc>', '<CMD>nohlsearch<CR>', { desc = 'Clear search highlight' })

-- `clipboard=autoselect` is not implemented yet
-- https://github.com/neovim/neovim/issues/2325.
-- You may find this workaround to be useful:
vnoremap('<LeftRelease>', '"*ygv', { desc = 'Yank selection to primary clipboard' })
vnoremap('<2-LeftRelease>', '"*ygv', { desc = 'Yank selection to primary  clipboard' })

-- Exit terminal mode in the builtin terminal with a shortcut that is a bit easier
-- for people to discover. Otherwise, you normally need to press <C-\><C-n>, which
-- is not what someone will guess without a bit more experience.
--
-- NOTE: This won't work in all terminal emulators/tmux/etc. Try your own mapping
-- or just use <C-\><C-n> to exit terminal mode
vim.keymap.set('t', '<Esc><Esc>', '<C-\\><C-n>', { desc = 'Exit terminal mode' })

-- Keybinds to make split navigation easier.
--  Use CTRL+<hjkl> to switch between windows
--
--  See `:help wincmd` for a list of all window commands
nnoremap('<M-h>', '<C-w><C-h>', { desc = 'Move focus to the left window' })
nnoremap('<M-l>', '<C-w><C-l>', { desc = 'Move focus to the right window' })
nnoremap('<M-j>', '<C-w><C-j>', { desc = 'Move focus to the lower window' })
nnoremap('<M-k>', '<C-w><C-k>', { desc = 'Move focus to the upper window' })
nnoremap('<M-H>', '<C-w>H', { desc = 'Move window to the left' })
nnoremap('<M-L>', '<C-w>L', { desc = 'Move window to the right' })
nnoremap('<M-J>', '<C-w>J', { desc = 'Move window to the lower' })
nnoremap('<M-K>', '<C-w>K', { desc = 'Move window to the upper' })
nnoremap('<M-w>', '<C-w>', { desc = 'Enter window command mode' })
-- nnoremap('<C-]>', '<C-w>}', { desc = 'Show definition in preview window' })
nnoremap('<M-w>O', '<CMD>tab split<CR>', { desc = 'Split the window in a new tab' })
-- 退出窗口逻辑：如果是全实例最后一个窗口，则 detach
nnoremap('<M-q>', function()
  local wins = vim.api.nvim_list_wins()
  if #wins > 1 then
    vim.cmd 'q'
    return
  end

  -- 最后一个窗口了，开始判断 UI 状态
  local uis = vim.api.nvim_list_uis()
  -- 检查是否存在 channel 1 (通常是 stdio)
  local has_chan_1 = vim.iter(uis):any(function(ui)
    return ui.chan == 1
  end)

  if has_chan_1 then
    -- 本地终端模式，直接退出
    vim.cmd 'q'
  else
    -- 远程或外部 UI 模式，尝试 detach
    -- 使用 pcall 防止在不支持 detach 的环境下报错
    local ok = pcall(vim.cmd, 'detach')
    if not ok then
      vim.cmd 'q'
    end
  end
end, { desc = 'Quit window or detach (smart)' })
nnoremap('<M-Q>', '<CMD>tabc<CR>', { desc = 'Close the current tab' })
nnoremap('<M-z>', '<CMD>wq<CR>', { desc = 'Save and quit the current window' })
nnoremap('<C-s>', '<CMD>w<CR>', { desc = 'Save current buffer' })
-- <C-y> 使用内置的 "向上滚一行"; <M-e> 保留为同一动作的别名. <C-e> 向下滚一行保持不变.
-- 注意 <M-e> 在 cmdline 模式另有含义 (见下方 cedit), 两者模式不同不冲突.
vim.keymap.set({ 'n', 'x' }, '<M-e>', '<C-y>', { desc = 'Scroll up one line (alias of <C-y>)' })

-- gf: 文件名含 URL 编码 (%20 等) 时先解码再打开，否则回退内置 gf (见 lua/util/gf.lua)
vim.keymap.set('n', 'gf', function()
  require('util.gf').gf()
end, { desc = 'gf with %XX (e.g. %20) decoding' })

vim.keymap.set('c', '<M-e>', '<C-f>', { noremap = true, desc = '将 vim.opt.cedit 设置为 Alt-e' })
vim.keymap.set('c', '<C-B>', '<Left>', { desc = 'Emacs-keys: Back one character' })
vim.keymap.set('c', '<C-F>', '<Right>', { desc = 'Emacs-keys: Forward one character' })
vim.keymap.set('c', '<C-A>', '<Home>', { desc = 'Emacs-keys: Beginning of line' })
vim.keymap.set('c', '<C-E>', '<End>', { desc = 'Emacs-keys: End of line' })
vim.keymap.set('c', '<A-b>', '<S-Left>', { desc = 'Emacs-keys: Back one word' })
vim.keymap.set('c', '<A-f>', '<S-Right>', { desc = 'Emacs-keys: Forward one word' })

-- 搜索模式 (/ 或 ?) 下连续输入三个 '-' 自动替换为 em dash '—'
-- NOTE: cmdline 的 expr 映射只会把返回值当纯文本插入, <BS> 等特殊键不会被执行,
-- 所以这里改用 CmdlineChanged + setcmdline() 直接改写命令行内容.
vim.api.nvim_create_autocmd('CmdlineChanged', {
  callback = function()
    local cmdtype = vim.fn.getcmdtype()
    if cmdtype ~= '/' and cmdtype ~= '?' then
      return
    end
    local line = vim.fn.getcmdline()
    if line:sub(-3) == '---' then
      vim.fn.setcmdline(line:sub(1, -4) .. '—')
    end
  end,
  desc = '搜索模式: --- 转 em dash',
})

-- Jump to window N in current tabpage: <alt>1..9
for i = 1, 9 do
  nnoremap(string.format('<M-%d>', i), function()
    vim.cmd(i .. 'wincmd w')
  end, { desc = 'Go to window ' .. i })
  tnoremap(string.format('<M-%d>', i), function()
    vim.cmd(i .. 'wincmd w')
  end, { desc = 'Go to window ' .. i })
end

-- 先检查光标下的字符是否为括号（parentheses, brackets, or braces）。如果是，则直接触发 do_fallback()，让原本的 matchit 插件来处理成对跳转。
local function ts_matchit_jump()
  local bufnr = vim.api.nvim_get_current_buf()
  local mode = vim.api.nvim_get_mode().mode

  -- 1. 定义 Fallback 映射表
  local fallback_map = {
    n = '<Plug>(MatchitNormalForward)',
    v = '<Plug>(MatchitVisualForward)',
    V = '<Plug>(MatchitVisualForward)',
    ['\22'] = '<Plug>(MatchitVisualForward)', -- CTRL-V
    o = '<Plug>(MatchitOperationForward)',
  }

  local fallback_key = fallback_map[mode:sub(1, 1)] or fallback_map['n']

  local function do_fallback()
    local key = vim.api.nvim_replace_termcodes(fallback_key, true, false, true)
    vim.api.nvim_feedkeys(key, 'm', false)
  end

  -- --- 新增逻辑：检查光标下是否为括号 ---
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2]
  -- 获取光标下的字符 (注意 Lua 索引从 1 开始)
  local char = line:sub(col + 1, col + 1)

  -- 如果光标下是常见的配对符号，直接使用 matchit
  if char:find '[%%(%)%[%]{}]' then
    return do_fallback()
  end
  -- ------------------------------------

  -- 2. 检查 Tree-sitter 可用性
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
  if not ok or not parser then
    return do_fallback()
  end

  local node = vim.treesitter.get_node { bufnr = bufnr, ignore_injections = false }
  if not node then
    return do_fallback()
  end

  -- 3. Julia 块容器类型
  local container_types = {
    'function_definition',
    'if_statement',
    'for_statement',
    'while_statement',
    'struct_definition',
    'module_definition',
    'quote_expression',
    'let_statement',
    'do_clause',
    'try_statement',
    'macro_definition',
    'compound_statement',
  }

  -- 4. 向上寻找最近的容器节点
  local parent = node
  while parent do
    local p_type = parent:type()
    local found = false
    for _, t in ipairs(container_types) do
      if p_type == t then
        found = true
        break
      end
    end
    if found then
      break
    end
    parent = parent:parent()
  end

  if not parent then
    return do_fallback()
  end

  -- 5. 计算跳转位置
  local start_row, start_col = parent:start()
  local end_row, end_col = parent:end_()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local cur_row = cursor[1] - 1

  if cur_row == start_row then
    -- 跳到末尾 end 关键字
    -- 这里减 3 是为了粗略对准 'end' 的位置，matchit 通常能更精确
    vim.api.nvim_win_set_cursor(0, { end_row + 1, math.max(0, end_col - 3) })
  else
    -- 跳到起始关键字 (function, if, 等)
    vim.api.nvim_win_set_cursor(0, { start_row + 1, start_col })
  end
end

-- 6. 绑定键位映射
vim.keymap.set('n', '%', ts_matchit_jump, { desc = 'TS Jump with Matchit Fallback' })
vim.keymap.set('n', 'g%', '<Plug>(MatchitNormalBackward)', { remap = true, desc = 'Matchit backward' })

-- 跳到下一个/上一个 *已关闭* 的折叠 (原生 zj/zk 不区分折叠开关状态)
-- 覆盖原生 ]z/[z (跳到当前打开折叠的首尾)
local function goto_closed_fold(cmd)
  local view = vim.fn.winsaveview()
  vim.cmd "normal! m'"
  for _ = 1, vim.v.count1 do
    while true do
      local prev = vim.fn.line '.'
      vim.cmd('keepjumps normal! ' .. cmd)
      local cur = vim.fn.line '.'
      if cur == prev then -- 没有更多折叠, 回到原位
        vim.fn.winrestview(view)
        return
      end
      if vim.fn.foldclosed(cur) ~= -1 then break end
    end
  end
end
vim.keymap.set({ 'n', 'x' }, ']z', function() goto_closed_fold 'zj' end, { desc = 'Next closed fold' })
vim.keymap.set({ 'n', 'x' }, '[z', function() goto_closed_fold 'zk' end, { desc = 'Prev closed fold' })

nnoremap('<C-n>', '<CMD>cnext<CR>', { desc = 'cnext' })
nnoremap('<C-p>', '<CMD>cprev<CR>', { desc = 'cnext' })

nnoremap('j', 'gj')
nnoremap('k', 'gk')
nnoremap('gj', 'j')
nnoremap('gk', 'k')
vim.keymap.set('x', 'j', 'gj', { noremap = true, silent = true })
vim.keymap.set('x', 'k', 'gk', { noremap = true, silent = true })
vim.keymap.set('x', 'gj', 'j', { noremap = true, silent = true })
vim.keymap.set('x', 'gk', 'k', { noremap = true, silent = true })

nnoremap('cd', ':tcd %:h<CR>', { desc = 'cd for current tab' })
-- cmap  expand("")<left><left>
vim.keymap.set('c', '<C-->', 'expand("")<left><left>', { desc = 'Insert word under cursor' })

-- NOTE: Some terminals have colliding keymaps or are not able to send distinct keycodes
vim.keymap.set('t', '<M-n>', '<C-\\><C-n>', { desc = 'Exit terminal mode' })

vim.keymap.set('t', '<M-w>', '<C-\\><C-n><C-w>', { desc = 'Enter window command mode (wincmd) and excute next key as window command' })

vim.keymap.set('v', '<M-f>', function()
  vim.lsp.buf.format()
  vim.cmd.normal() -- 回到 normal 模式
end, {
  silent = true,
  desc = 'Format selection',
})

local git_merge = require 'util.gitmerge'
vim.keymap.set('n', '<leader>gh', function()
  git_merge.smart_diffget(2)
end, { desc = 'Get LOCAL and clean markers' })
vim.keymap.set('n', '<leader>gl', function()
  git_merge.smart_diffget(3)
end, { desc = 'Get REMOTE and clean markers' })

vim.keymap.set('n', '<leader>*', require('util.search').search_cword_in_buffers, {
  desc = 'Search cword in all open buffers',
})
-- NOTE:
-- 如何清空 qf
--  :cexpr []
--  or
--  :cex []

-- Visual Mode: 搜索选中的文本
vim.keymap.set('x', '<leader>*', function()
  -- 1. 获取选中的文本
  local region = vim.fn.getregion(vim.fn.getpos 'v', vim.fn.getpos '.', { type = vim.fn.mode() })
  local text = table.concat(region, '\n')

  -- 2. 处理转义：使用 shellescape 替代手动 escape
  local pattern = vim.fn.shellescape(text)

  -- 3. 确定范围
  local ext = vim.fn.expand '%:e'
  local target = (ext ~= '') and ('**/*.' .. ext) or '*'

  -- 4. 构造命令
  local cmd = string.format(':silent grep %s %s', pattern, target)

  -- 5. 执行 feedkeys，先 Esc 退出 visual mode
  local keys = vim.api.nvim_replace_termcodes('<Esc>' .. cmd, true, false, true)
  vim.api.nvim_feedkeys(keys, 'n', false)
end, { desc = 'Grep selection with current extension' })

vim.keymap.set('n', '<space>qo', ':copen<CR>', { desc = 'Open [Q]uickfix' })
vim.keymap.set('n', '<space>qc', ':cclose<CR>', { desc = 'Close [Q]uickfix' })
-- Diagnostic keymaps
nnoremap('<space>qf', vim.diagnostic.setloclist, { desc = 'Open diagnostic [Q]uickfix list' })

-- resize windwos
-- Alt + < (即 Alt + Shift + ,)
vim.keymap.set('n', '<M-S-,>', '10<C-w><', { desc = 'Decrease window width' })
-- Alt + > (即 Alt + Shift + .)
vim.keymap.set('n', '<M-S-.>', '10<C-w>>', { desc = 'Increase window width' })
-- Alt + Shift + =
vim.keymap.set('n', '<M-S-=>', '<C-w>+<C-w>+<C-w>+<C-w>+<C-w>-')
-- Alt + Shift + -
vim.keymap.set('n', '<M-S-->', '<C-w>-<C-w>-<C-w>-<C-w>-<C-w>+')

-- 1. 核心预览逻辑：强制在上方打开并禁用 LSP
local function qf_preview_logic()
  local qf_idx = vim.fn.line '.'
  local qf_list = vim.fn.getqflist()
  local entry = qf_list[qf_idx]

  if entry and entry.bufnr > 0 then
    local filename = vim.api.nvim_buf_get_name(entry.bufnr)

    -- 临时保存并修改 splitbelow 选项，确保预览窗在 QF 上方
    local save_splitbelow = vim.opt.splitbelow:get()
    vim.opt.splitbelow = false

    -- 使用 noautocmd 防止启动 LSP
    vim.cmd('noautocmd pedit +' .. entry.lnum .. ' ' .. vim.fn.fnameescape(filename))

    -- 还原 splitbelow 设置
    vim.opt.splitbelow = save_splitbelow

    -- 设置 Buffer 属性：不进列表
    vim.api.nvim_set_option_value('buflisted', false, { buf = entry.bufnr })

    -- 手动恢复语法高亮
    local ft = vim.filetype.match { filename = filename }
    if ft then
      vim.api.nvim_set_option_value('syntax', ft, { buf = entry.bufnr })
    end
  end
end

-- 2. 全局导航逻辑：外部按 M-n/p 时跳转到 QF 并预览
local function qf_global_nav(direction)
  local qf_winid = nil
  for _, win in ipairs(vim.fn.getwininfo()) do
    if win.quickfix == 1 then
      qf_winid = win.winid
      break
    end
  end

  if not qf_winid then
    vim.cmd 'copen'
    qf_winid = vim.api.nvim_get_current_win()
  end

  vim.api.nvim_set_current_win(qf_winid)
  vim.cmd(direction == 'next' and 'normal! j' or 'normal! k')
  qf_preview_logic()
end

-- 3. 全局快捷键映射
vim.keymap.set('n', '<M-n>', function()
  qf_global_nav 'next'
end, { desc = 'QF: Next & Preview' })
vim.keymap.set('n', '<M-p>', function()
  qf_global_nav 'prev'
end, { desc = 'QF: Prev & Preview' })

-- 4. QuickFix 窗口自动命令
vim.api.nvim_create_autocmd('FileType', {
  pattern = 'qf',
  group = vim.api.nvim_create_augroup('QuickFixCustomMappings', { clear = true }),
  callback = function()
    local opts = { buffer = true, silent = true }

    -- 跳转逻辑：关闭预览并回到主编辑区
    local function jump_to_main(split_cmd)
      -- qf window 同时用于 quickfix/location-list，但跳转命令不同：
      -- quickfix 用 :cc，location-list 用 :ll，否则会报 E42: No Errors
      local wininfo = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1] or {}
      local is_loclist = wininfo.loclist == 1
      local qf_idx = vim.fn.line '.'
      vim.cmd 'pclose'

      local target_win = nil
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local buf = vim.api.nvim_win_get_buf(win)
        if vim.bo[buf].buftype ~= 'quickfix' and not vim.wo[win].previewwindow then
          target_win = win
          break
        end
      end

      if target_win then
        vim.api.nvim_set_current_win(target_win)
      else
        vim.cmd 'wincmd k'
      end

      if split_cmd then
        vim.cmd(split_cmd)
      end
      vim.cmd(qf_idx .. (is_loclist and 'll' or 'cc'))
    end

    -- QF 内部 M-n / M-p
    vim.keymap.set('n', '<M-n>', function()
      vim.cmd 'normal! j'
      qf_preview_logic()
    end, opts)
    vim.keymap.set('n', '<M-p>', function()
      vim.cmd 'normal! k'
      qf_preview_logic()
    end, opts)

    -- 分屏与打开
    vim.keymap.set('n', '<C-v>', function()
      jump_to_main 'vsplit'
    end, opts)
    vim.keymap.set('n', '<C-s>', function()
      jump_to_main 'split'
    end, opts)
    vim.keymap.set('n', '<CR>', function()
      jump_to_main()
    end, opts)

    -- 手动预览与关闭
    vim.keymap.set('n', 'p', qf_preview_logic, opts)
  end,
})

vim.keymap.set('v', 'gy', function()
  -- 使用 nvim_feedkeys 模拟真实的按键操作
  -- 'x' 模式表示同步执行，这样后续的代码能立刻拿到寄存器内容
  local keys = vim.api.nvim_replace_termcodes('"ay', true, false, true)
  vim.api.nvim_feedkeys(keys, 'x', false)

  -- 2. 使用原生 API 获取寄存器 a 的内容
  local content = vim.fn.getreg 'a'

  -- 3. OSC 52 的 copy 函数要求输入是一个 table（每一行是一个元素）
  -- 我们使用 vim.split 将获取到的内容按换行符切割
  local lines = vim.split(content, '\n', { plain = true })

  -- 4. 调用内置 OSC 52 handler 发送到 '*'
  -- 注意：require('...').copy('*') 返回的是一个处理函数，所以后面要再跟一个 ()
  require('vim.ui.clipboard.osc52').copy '*'(lines)

  -- 可选：在命令行显示提示
  print "已同步到寄存器 'a' 和本地 Primary (*)"
end, { desc = 'Copy selection to reg a and send via OSC 52 to *' })

-- ============================================================================
-- Claude Code 行号引用 (原 plugin/claude_keymap.vim)
-- ============================================================================
-- 生成 Claude Code 能识别的引用 (如 @lua/config/keymaps.lua:123-456), 再按环境复制:
--   tmux 中   -> tmux buffer (用 tmux paste-buffer / prefix-] 粘贴)
--   终端 UI   -> OSC 52, 直接写入终端所在机器的剪贴板
--   GUI UI    -> + 寄存器, 走 clipboard provider (如 Neovide)
local function copy_to_smart_clipboard(text)
  if vim.env.TMUX and vim.env.TMUX ~= '' then
    vim.system({ 'tmux', 'set-buffer', '--', text }):wait()
  elseif vim.iter(vim.api.nvim_list_uis()):any(function(ui)
    return ui.stdout_tty
  end) then
    -- copy('+') 返回的是处理函数, 入参要求是按行切分的 list
    require('vim.ui.clipboard.osc52').copy '+'(vim.split(text, '\n', { plain = true }))
  else
    -- nvim_ui_send 只发给 stdout_tty 的 UI, GUI 收不到 OSC 52
    vim.fn.setreg('+', text)
  end
end

local claude = require 'util.claude'

--- @param line_start? integer 省略则取光标所在行
--- @param line_end? integer 省略则与起始行相同
local function copy_line_reference(line_start, line_end)
  local reference = claude.get_line_reference(line_start, line_end)
  copy_to_smart_clipboard(reference)
  vim.notify('Generated reference: ' .. reference, vim.log.levels.INFO)
end

nnoremap('<leader>y', function()
  copy_line_reference()
end, { desc = 'Copy Claude line reference' })

vnoremap('<leader>y', function()
  -- 先在 visual 模式仍活跃时读出选区, 再退出 visual 模式 (对齐原 :<C-u> 的行为)
  local line_start, line_end = claude.visual_range()
  vim.cmd 'normal! \27'
  copy_line_reference(line_start, line_end)
end, { desc = 'Copy Claude line reference (selection)' })

vim.keymap.set('n', '<leader>cf', function()
  if vim.fn.exists ':Cfilter' == 2 then
    return ':Cfilter! //<Left>'
  else
    -- 先加载 cfilter，然后执行命令，最后左移一格让光标停在 // 中间
    return ':packadd cfilter | Cfilter! //<Left>'
  end
end, { expr = true, desc = 'Quickfix filter (exclude)' })
-- NOTE:
-- 如果过滤错了，执行一次 :colder 就能退回上一步。

vim.cmd [[nnoremap <leader>gdv :Gvdiffsplit<cr>
nnoremap <leader>gds :Ghdiffsplit<cr>
]]

vim.keymap.set('n', '<leader>gdl', function()
  local n = vim.v.count
  if n > 0 then
    vim.cmd('GdiffPrev ' .. n)
  else
    vim.cmd 'GdiffPrev'
  end
end, { desc = 'Git diff against previous version of current file' })

vim.keymap.set('n', '<leader>gel', function()
  local n = vim.v.count
  if n > 0 then
    vim.cmd('GeditPrev ' .. n)
  else
    vim.cmd 'GeditPrev'
  end
end, { desc = 'Git edit previous version of current file in current window' })

vim.keymap.set(
  'n',
  '<leader>gdp',
  ':sil !kitten @ launch --type=overlay --cwd=current git difftool -d --no-gui<cr>',
  { desc = 'Git difftool in kitty overlay' }
)
-- <C-i> 与 <Tab> 分离:
-- vim/nvim key model 把 <C-i> 归一为 <Tab> (同字节 0x09).
-- kitty.conf 把 ctrl+i 重映射为 \e[25~ (vt220 F13), 物理 <Tab> 仍发 \t,
-- nvim TUI 把前者解码成独立的 <F13> keystroke, 于是两键可分别绑定.
-- 分工 (行内补全侧见 lua/plugins/minuet.lua):
--   <Tab>  -> normal: 第二 leader (见下);  insert: LuaSnip 展开/跳转, 否则真 tab
--   <F13>  -> normal: :h CTRL-I (jumplist newer);  insert: 接受 AI 行内补全
vim.keymap.set('n', '<F13>', '<C-i>', { desc = 'Jumplist newer (original C-i)' })

-- Neovide 不经过 kitty.conf，但作为 GUI 会通过 nvim_input 独立发送 <C-i>（与 <Tab> 分离），
-- 这里把 <C-i> 转发到 <F13>（remap = true），让 Neovide 与 Kitty 共用同一套 <F13> 绑定。
if vim.g.neovide then
  vim.keymap.set({ 'i', 'c' }, '<C-i>', '<F13>', { remap = true, desc = 'Map <C-i> to <F13> (Neovide)' })
end

-- <Tab> 作为 normal 模式的第二 leader.
-- 前提是它没有独立动作: 只要存在 <Tab>x 这类映射, 单独按 <Tab> 就会等
-- 'timeoutlen'; 若不显式占位, 超时后还会落回默认的 <Tab> (= jumplist newer,
-- 已经归 <F13> 了). 所以这里用 <Nop> 把单按吃掉, which-key 负责弹出候选.
vim.keymap.set('n', '<Tab>', '<Nop>', { desc = 'Tab leader' })
-- 往这里加 <Tab>x 系列, 例如:
--   vim.keymap.set('n', '<Tab>h', '<C-w>h', { desc = 'Window left' })
-- <Tab> (insert): LuaSnip expand/jump > literal tab. No inline AI completion
-- here on purpose; ftplugin/markdown.lua extends this chain with table-cell nav.
vim.keymap.set('i', '<Tab>', function()
  if require('luasnip').expand_or_locally_jumpable() then
    return '<Plug>luasnip-expand-or-jump'
  else
    return '<Tab>'
  end
end, { expr = true, remap = true, replace_keycodes = true, silent = true, desc = 'LuaSnip expand/jump or tab' })

-- 注意: \eOM 是标准 SS3 keypad-Enter, nvim TUI 把它解码为 <kEnter> keystroke,
-- keymap 层看到的是 <kEnter>, 不是 raw <Esc>OM. 所以绑 <kEnter> 才对.
-- (zsh 没这层 SS3 解码, 所以那边可以直接绑 \eOM)
vim.keymap.set('n', '<kEnter>', function()
  local last = vim.fn.histget('cmd', -1)
  if last == '' then
    return
  end
  vim.cmd(last)
end, { desc = 'Run last command' })

-- Clear highlights on search when pressing <Esc> in normal mode
-- Keymaps moved to config/keymaps.lua
