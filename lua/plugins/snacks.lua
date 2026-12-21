--- 生成打开某个 picker 的回调, 给 keymap 和用户命令用
local function pick(source, opts)
  return function()
    require('snacks').picker.pick(source, vim.deepcopy(opts or {}))
  end
end

-- snacks 预览过的 buffer 再次显示时, number/signcolumn/winhighlight 会被重置成全局值
-- (snacks/picker/core/preview.lua 的 BufWinEnter), terminal 因此冒出行号.
-- 这里抢先清掉它的标记, 改为恢复 Neovim 在 TermOpen 时设置的窗口选项.
-- 必须用 vim.wo[win][0] (:setlocal); vim.wo.number 等价于 :set, 会连全局值一起改掉
local function restore_terminal_wo(ev)
  local win = vim.api.nvim_get_current_win()
  local is_float = vim.api.nvim_win_get_config(win).relative ~= ''
  if is_float or vim.bo[ev.buf].buftype ~= 'terminal' or not vim.b[ev.buf].snacks_previewed then
    return
  end
  vim.b[ev.buf].snacks_previewed = nil
  local wo = vim.wo[win][0]
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = 'no'
  wo.foldcolumn = '0'
  wo.wrap = false
  wo.list = false
  wo.cursorline = vim.go.cursorline
  wo.winhighlight = 'StatusLine:StatusLineTerm,StatusLineNC:StatusLineTermNC'
end

-- buffers 的 pos 是打开 picker 时记下的, 跳转时可能已经越界, 报 "Invalid cursor line: out of range":
--   * terminal: 预览会把它缩到浮窗的高度, 行数随之变少
--   * 未加载的 buffer (行数为 0): 文件可能已在磁盘上变短
-- 去掉 pos 后由 :buffer 自己回到上次的位置
local function drop_stale_pos(item)
  if item.buftype == 'terminal' or item.pos[1] > vim.api.nvim_buf_line_count(item.buf) then
    item.pos = nil
  end
end

--- 列出所有 tab, 可按 tab 内任意窗口的文件名搜索; normal 模式下 d 关闭 tab.
--- 左侧下方是选中 tab 的窗口列表, 右侧预览激活窗口的内容
local function tabs_picker()
  local function win_name(win, mods)
    local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
    return name == '' and '[No Name]' or vim.fn.fnamemodify(name, mods)
  end

  local items = {}
  local max_lines = 0
  for i, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local wins = vim.api.nvim_tabpage_list_wins(tab)
    local cur_win = vim.api.nvim_tabpage_get_win(tab)
    local cur_name = win_name(cur_win, ':t')
    local search = { i, cur_name }
    local win_lines = { '   WinID  Buf#     File' }
    for _, win in ipairs(wins) do
      local path = win_name(win, ':~:.')
      table.insert(search, path)
      table.insert(win_lines, ('%s %-6d %-8d %s'):format(win == cur_win and '->' or '  ', win, vim.api.nvim_win_get_buf(win), path))
    end
    max_lines = math.max(max_lines, #win_lines)
    table.insert(items, {
      tabnr = i,
      label = ('Tab %d: %s'):format(i, cur_name),
      text = table.concat(search, ' '),
      win_lines = win_lines,
      -- 以下给 file 预览器用
      buf = vim.api.nvim_win_get_buf(cur_win),
      pos = vim.api.nvim_win_get_cursor(cur_win),
      preview_title = cur_name,
    })
  end

  --- 在 tab 列表下方加一个空 box, snacks 会为带边框的 box 建窗口, 窗口列表就写在里面
  local function add_win_list(layout)
    local root = layout.layout
    local win_list = {
      box = 'vertical',
      border = root[#root].border, -- 两种布局的最后一项都是 preview, 边框和它保持一致
      title = 'Windows',
      height = math.min(max_lines, math.floor(vim.o.lines * 0.3)),
      w = { tab_win_list = true },
    }
    if root.box == 'horizontal' then -- default 布局: { tab 列表, preview }
      root[1] = { box = 'vertical', root[1], win_list }
    else -- 屏幕较窄时的 vertical 布局: { input, list, preview }
      table.insert(root, #root, win_list)
    end
  end

  local function preview_tab(ctx)
    for _, win in pairs(ctx.picker.layout.box_wins) do
      if win.opts.w.tab_win_list and win:buf_valid() then
        vim.api.nvim_buf_set_lines(win.buf, 0, -1, false, ctx.item.win_lines)
      end
    end
    return require('snacks').picker.preview.file(ctx)
  end

  --- 关闭 picker 后对选中的 tab 执行 cmd
  local function on_tab(cmd)
    return function(picker, item)
      picker:close()
      if item then
        vim.cmd[cmd] { args = { item.tabnr } }
      end
    end
  end

  require('snacks').picker {
    title = 'Tabs',
    items = items,
    format = function(item)
      return { { item.label, 'SnacksPickerLabel' } }
    end,
    layout = { config = add_win_list },
    preview = preview_tab,
    confirm = on_tab 'tabnext',
    actions = { close_tab = on_tab 'tabclose' },
    win = { input = { keys = { d = { 'close_tab', mode = 'n' } } } },
  }
end

--- 在 cwd 的 Markdown 里搜未完成的 todo (`- [ ] ...`)
---@param days integer 只搜最近几天修改过的文件, 0 表示全部
local function markdown_todos_picker(days)
  local cwd = vim.fn.getcwd()
  local real_cwd = vim.uv.fs_realpath(cwd)
  if real_cwd == '/' or real_cwd == vim.uv.fs_realpath(vim.env.HOME) then
    vim.notify('MarkdownTodos: refusing to search in ' .. cwd, vim.log.levels.ERROR)
    return
  end

  local opts = {
    title = 'Markdown Todos',
    cwd = cwd,
    search = [[^\s*[-*+]\s*\[ \]\s+\S]],
    live = false,
    supports_live = false,
  }
  if days > 0 then
    local cmd = { 'find', '.', '-path', '*/.*', '-prune', '-o', '-type', 'f', '-name', '*.md', '-mtime', '-' .. days, '-printf', '%P\n' }
    local res = vim.system(cmd, { cwd = cwd, text = true }):wait()
    if res.code ~= 0 then
      vim.notify('MarkdownTodos: find failed: ' .. res.stderr, vim.log.levels.ERROR)
      return
    end
    opts.dirs = vim.split(res.stdout, '\n', { trimempty = true })
    if #opts.dirs == 0 then
      vim.notify(('No markdown files modified in the last %d days'):format(days), vim.log.levels.INFO)
      return
    end
    opts.title = ('Markdown Todos (%dd)'):format(days)
    -- 指定 dirs 时 snacks 不会给 item 设 cwd, 而上面的路径都是相对 cwd 的
    opts.transform = function(item)
      item.cwd = cwd
    end
  else
    opts.glob = '*.md'
  end
  require('snacks').picker.grep(opts)
end

-- 公式预览是否持续开启 (光标碰到公式就弹出), 这里是启动时的默认值, 运行时用 <leader>tp 切换
local math_always = false

-- 注意: 运行时必须改 Snacks.image.config, 它是 setup 时 deepcopy 出来的, 改 opts 或 Snacks.config.image 都不生效

--- 只预览一次光标下的公式, 光标一动就消失
local function peek_math()
  local image = require('snacks').image
  image.config.math.enabled = true
  image.doc.hover()
  -- 查找是异步的, 同一范围的回调按顺序执行, 所以这里一定在 hover 找完公式之后才还原.
  -- 还原后 snacks 在下一次 CursorMoved 找不到公式, 会自己关掉浮窗
  image.doc.at_cursor(function(src)
    image.config.math.enabled = math_always
    if not src then
      vim.notify('No math or image under cursor', vim.log.levels.INFO)
    end
  end)
end

local function toggle_math()
  local image = require('snacks').image
  math_always = not math_always
  image.config.math.enabled = math_always
  -- 先关掉旧浮窗; 开启时立刻预览光标下的公式, 不必等下一次 CursorMoved
  image.doc.hover_close()
  if math_always and vim.b.snacks_image_attached then
    image.doc.hover()
  end
  vim.notify('Math preview ' .. (math_always and 'enabled' or 'disabled'), vim.log.levels.INFO)
end

return {
  {
    'folke/snacks.nvim',
    priority = 1000,
    lazy = false,
    keys = {
      { '<leader>fh', pick 'help', desc = '[F]ind [H]elp' },
      { '<leader>fk', pick 'keymaps', desc = '[F]ind [K]eymaps' },
      { '<leader>ff', pick 'files', desc = '[F]ind [F]iles' },
      { '<leader>fs', pick 'pickers', desc = '[F]ind [S]elect Picker' },
      { '<leader>fw', pick 'grep_word', desc = '[F]ind current [W]ord' },
      { '<leader>fg', pick 'grep', desc = '[F]ind by [G]rep' },
      { '<leader>fd', pick 'diagnostics', desc = '[F]ind [D]iagnostics' },
      {
        '<leader>fr',
        function()
          require('snacks').picker.resume()
        end,
        desc = '[F]ind [R]esume',
      },
      { '<leader>f.', pick 'recent', desc = '[F]ind Recent Files ("." for repeat)' },
      { '<leader><leader>', pick 'buffers', desc = '[ ] Find existing buffers' },
      { '<leader>/', pick 'lines', desc = '[/] Fuzzily search in current buffer' },
      { '<leader>f/', pick 'grep_buffers', desc = '[F]ind [/] in Open Files' },
      { '<leader>fn', pick('files', { cwd = vim.fn.stdpath 'config' }), desc = '[F]ind [N]eovim files' },
      { '<leader>fp', pick('files', { cwd = vim.fs.joinpath(vim.fn.stdpath 'data', 'lazy') }), desc = '[F]ind Neovim [P]lug files' },
      { '<leader>ft', tabs_picker, desc = '[F]ind [T]abs (fuzzy)' },
      {
        '<leader>fT',
        function()
          markdown_todos_picker(5)
        end,
        desc = '[F]ind Markdown [T]odos',
      },
      { '<leader>fN', pick 'notifications', desc = '[F]ind [N]otification history' },
      { '<leader>fm', pick 'marks', desc = '[F]ind [M]arks' },
      { '<leader>te', pick 'explorer', desc = '[T]oggle [E]xplorer' },
      { '<localleader>p', peek_math, desc = '[P]eek math image once' },
      { '<leader>tp', toggle_math, desc = '[T]oggle math [P]review' },
    },
    init = function()
      vim.api.nvim_create_autocmd('BufWinEnter', {
        desc = 'Restore terminal window options after a snacks preview',
        group = vim.api.nvim_create_augroup('SnacksTerminalWo', { clear = true }),
        callback = restore_terminal_wo,
      })
      vim.api.nvim_create_user_command('Marks', pick 'marks', { desc = 'Fuzzy search marks (snacks picker)' })
      vim.api.nvim_create_user_command('MarkdownTodos', function(cmd)
        local days = tonumber(cmd.args == '' and 5 or cmd.args)
        if not days then
          vim.notify('MarkdownTodos: expected number of days (0 for all)', vim.log.levels.WARN)
          return
        end
        markdown_todos_picker(days)
      end, { nargs = '?', desc = 'Fuzzy search unfinished Markdown todos in cwd (default: last 5 days, 0 for all)' })
    end,
    -- 没列出的模块 (dashboard, indent, scroll, ...) 默认就是关闭的
    ---@type snacks.Config
    opts = {
      explorer = { enabled = true },
      input = { enabled = true },
      notifier = { enabled = true },
      picker = {
        enabled = true,
        matcher = { frecency = true },
        sources = {
          buffers = {
            transform = drop_stale_pos,
            jump = { reuse_win = true }, -- buffer 已经在当前 tab 显示时, 直接跳到那个窗口
          },
        },
      },
      image = {
        enabled = vim.g.snacks_image_enabled,
        math = {
          enabled = math_always, -- 默认值见文件上方的 math_always
          -- 模板里的 `${header}` 取自文档中 `snacks: header start` 与 `snacks: header end` 两行注释之间的内容
          typst = {
            tpl = [[
        #import "@preview/physica:0.9.8": *
        #set page(width: auto, height: auto, margin: (x: 2pt, y: 2pt))
        #show math.equation.where(block: false): set text(top-edge: "bounds", bottom-edge: "bounds")
        #set text(size: 12pt, fill: rgb("${color}"))
        ${header}
        ${content}]],
          },
          latex = {
            font_size = 'large', -- see https://www.sascha-frank.com/latex-font-size.html
            -- latex 文档会自动带上自己的宏包, 这里主要给 markdown 用
            packages = { 'amsmath', 'amssymb', 'mathrsfs', 'amsfonts', 'amscd', 'mathtools', 'braket' },
            tpl = [[
        \documentclass[preview,border=0pt,varwidth,12pt]{standalone}
        \usepackage{${packages}}

        \makeatletter
        \renewenvironment{equation}{\begin{equation*}}{\end{equation*}}
        \makeatother

        \begin{document}
        ${header}
        { \${font_size} \selectfont
          \color[HTML]{${color}}
        ${content}}
        \end{document}]],
          },
        },
        doc = {
          inline = false, -- 只用浮窗预览, 不在 buffer 里内嵌渲染
          max_width = 100,
          max_height = 60,
        },
      },
    },
  },
}
