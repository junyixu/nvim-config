local function clamp_buf_pos(buf, pos)
  if type(pos) ~= 'table' then
    return pos
  end
  local lnum = tonumber(pos[1]) or 0
  local col = tonumber(pos[2]) or 0
  if lnum <= 0 then
    return pos
  end

  if not (vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf)) then
    return pos
  end

  local line_count = vim.api.nvim_buf_line_count(buf)
  if line_count < 1 then
    line_count = 1
  end
  if lnum > line_count then
    lnum = line_count
  elseif lnum < 1 then
    lnum = 1
  end

  col = math.max(col, 0)
  local line = ''
  if vim.api.nvim_buf_is_valid(buf) then
    line = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1] or ''
  end
  col = math.min(col, #line)

  return { lnum, col }
end

local function win_set_numbers(win, number, relativenumber)
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  vim.wo[win].number = number
  vim.wo[win].relativenumber = relativenumber
end

local function buf_set_numbers(buf, number, relativenumber)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    pcall(win_set_numbers, win, number, relativenumber)
  end
end

local function win_disable_numbers_for_terminal(win, expected_buf)
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  vim.api.nvim_win_call(win, function()
    local current_buf = vim.api.nvim_win_get_buf(win)
    if expected_buf ~= nil and current_buf ~= expected_buf then
      return
    end
    if not (current_buf and vim.api.nvim_buf_is_valid(current_buf) and vim.bo[current_buf].buftype == 'terminal') then
      return
    end

    if vim.w._snacks_term_saved_number == nil then
      -- Terminal windows often start with `nonumber` from Neovim defaults.
      -- For restoring to a normal buffer, use the global defaults instead of
      -- capturing the current terminal window state.
      vim.w._snacks_term_saved_number = vim.o.number
      vim.w._snacks_term_saved_relativenumber = vim.o.relativenumber
    end
    vim.wo.number = false
    vim.wo.relativenumber = false
  end)
end

local function win_restore_numbers_if_saved(win)
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  vim.api.nvim_win_call(win, function()
    if vim.w._snacks_term_saved_number == nil and vim.w._snacks_term_saved_relativenumber == nil then
      return
    end
    local buf = vim.api.nvim_get_current_buf()
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == 'terminal' then
      return
    end
    vim.wo.number = vim.o.number
    vim.wo.relativenumber = vim.o.relativenumber
    vim.w._snacks_term_saved_number = nil
    vim.w._snacks_term_saved_relativenumber = nil
  end)
end

local function tab_restore_numbers_if_saved(tab)
  if not (tab and vim.api.nvim_tabpage_is_valid(tab)) then
    return
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    local cfg = vim.api.nvim_win_get_config(win)
    if cfg.relative == '' then
      win_restore_numbers_if_saved(win)
    end
  end
end

local function is_terminal_item(item)
  if not item then
    return false
  end
  if item.buftype == 'terminal' then
    return true
  end
  local buf = item.buf
  if buf and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == 'terminal' then
    return true
  end
  if type(item.name) == 'string' and item.name:match '^term://' then
    return true
  end
  if type(item.file) == 'string' and item.file:match '^term://' then
    return true
  end
  return false
end

local function buffers_transform(item)
  if is_terminal_item(item) then
    item.pos = nil
    return item
  end
  if item and item.buf and item.pos then
    item.pos = clamp_buf_pos(item.buf, item.pos)
  end
  return item
end

local function terminal_aware_jump(picker, item, action)
  local ok_selected, selected = pcall(function()
    return picker:selected { fallback = true }
  end)
  if ok_selected and type(selected) == 'table' then
    for _, it in ipairs(selected) do
      if is_terminal_item(it) then
        it.pos = nil
      elseif it and it.buf and it.pos then
        it.pos = clamp_buf_pos(it.buf, it.pos)
      end
    end
  end

  local cmd = action and action.cmd or 'edit'
  local origin_win = picker and picker.main or nil

  -- Special-case terminal buffers: don't set cursor positions, and prefer
  -- reusing an existing terminal window (Telescope-like behavior).
  local first = ok_selected and selected and selected[1] or nil
  if is_terminal_item(first) and first and first.buf and vim.api.nvim_buf_is_valid(first.buf) then
    local buf = first.buf
    vim.bo[buf].buflisted = true

    if picker.opts.jump and picker.opts.jump.close then
      picker:close()
    else
      vim.api.nvim_set_current_win(picker.main)
    end

    local current_tab = vim.api.nvim_get_current_tabpage()
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      if vim.api.nvim_win_is_valid(win) then
        local cfg = vim.api.nvim_win_get_config(win)
        if cfg.relative == '' and vim.api.nvim_win_get_tabpage(win) == current_tab then
          vim.api.nvim_set_current_win(win)
          win_disable_numbers_for_terminal(win, buf)
          vim.schedule(function()
            win_disable_numbers_for_terminal(win, buf)
          end)
          return
        end
      end
    end

    local open_cmd = ({
      edit = 'buffer',
      split = 'sbuffer',
      vsplit = 'vert sbuffer',
      tab = 'tab sbuffer',
      drop = 'buffer',
      tabdrop = 'tab sbuffer',
    })[cmd] or 'buffer'

    vim.cmd(('%s %d'):format(open_cmd, buf))
    local win = vim.api.nvim_get_current_win()
    win_disable_numbers_for_terminal(win, buf)
    vim.schedule(function()
      win_disable_numbers_for_terminal(win, buf)
    end)
    return
  end

  local actions = require 'snacks.picker.actions'
  local ok, err = pcall(actions.jump, picker, item, action or {})
  if not ok then
    if type(err) == 'string' and err:match 'Cursor position outside buffer' then
      local retry_ok, retry_selected = pcall(function()
        return picker:selected { fallback = true }
      end)
      if retry_ok and type(retry_selected) == 'table' then
        for _, it in ipairs(retry_selected) do
          it.pos = nil
        end
      end
      ok, err = pcall(actions.jump, picker, item, action or {})
    end
  end
  if not ok then
    error(err)
  end

  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  local opened_is_terminal = vim.bo[buf].buftype == 'terminal'

  if opened_is_terminal then
    win_disable_numbers_for_terminal(win, buf)
    vim.schedule(function()
      buf_set_numbers(buf, false, false)
      win_disable_numbers_for_terminal(win, buf)
    end)
    return
  end

  local post_tab = vim.api.nvim_get_current_tabpage()
  local post_win = win
  vim.schedule(function()
    -- Restore for the destination window, and also any other windows in the tab
    -- that were previously "terminal-styled" by Snacks.
    win_restore_numbers_if_saved(post_win)
    tab_restore_numbers_if_saved(post_tab)
  end)
  -- Some Lua callbacks may toggle window options after the jump; run again.
  vim.defer_fn(function()
    pcall(win_restore_numbers_if_saved, post_win)
    pcall(tab_restore_numbers_if_saved, post_tab)
  end, 10)
end

local function get_tabs()
  local tabs = {}
  local tabpages = vim.api.nvim_list_tabpages()
  for i, tabpage in ipairs(tabpages) do
    local wins = vim.api.nvim_tabpage_list_wins(tabpage)
    local cur_win = vim.api.nvim_tabpage_get_win(tabpage)
    local cur_buf = vim.api.nvim_win_get_buf(cur_win)
    local cur_name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(cur_buf), ':t')
    if cur_name == '' then
      cur_name = '[No Name]'
    end

    local preview_lines = {}
    local search_parts = { tostring(i), cur_name }
    table.insert(preview_lines, ('Tab %d: %d window%s'):format(i, #wins, #wins == 1 and '' or 's'))
    table.insert(preview_lines, ('%-6s %-8s %s'):format('WinID', 'Buf#', 'File'))
    table.insert(preview_lines, string.rep('-', 40))
    for _, win in ipairs(wins) do
      local win_buf = vim.api.nvim_win_get_buf(win)
      local bufname = vim.api.nvim_buf_get_name(win_buf)
      if bufname == '' then
        bufname = '[No Name]'
      end
      local rel = vim.fn.fnamemodify(bufname, ':~:.')
      local base = vim.fn.fnamemodify(bufname, ':t')
      table.insert(search_parts, rel)
      table.insert(search_parts, base)
      local win_marker = (win == cur_win) and '->' or '  '
      table.insert(preview_lines, ('%s %-6d %-8d %s'):format(win_marker, win, win_buf, rel))
    end
    if #wins == 0 then
      table.insert(preview_lines, 'No windows in tab')
    end

    table.insert(tabs, {
      idx = i,
      tabnr = i,
      tabpage = tabpage,
      label = ('Tab %d: %s'):format(i, cur_name),
      text = table.concat(search_parts, ' '),
      preview = {
        text = table.concat(preview_lines, '\n'),
        ft = 'text',
      },
    })
  end
  return tabs
end

local function tabs_picker()
  require('snacks').picker {
    title = 'Tabs',
    items = get_tabs(),
    format = function(item)
      return { { item.label, 'SnacksPickerLabel' } }
    end,
    matcher = { fuzzy = true, smartcase = true },
    confirm = function(picker, item)
      picker:close()
      vim.cmd(('tabnext %d'):format(item.tabnr))
    end,
    preview = 'preview',
    actions = {
      close_tab = function(picker, item)
        picker:close()
        vim.cmd(('tabclose %d'):format(item.tabnr))
      end,
    },
    win = {
      input = {
        keys = {
          ['d'] = { 'close_tab', mode = { 'n' } },
        },
      },
    },
  }
end

local function recent_markdown_files(cwd, days)
  local res = vim
    .system(
      { 'find', '.', '-path', '*/.*', '-prune', '-o', '-type', 'f', '-name', '*.md', '-mtime', '-' .. days, '-printf', '%P\n' },
      {
        cwd = cwd,
        text = true,
      }
    )
    :wait()
  if res.code ~= 0 then
    return nil, res.stderr
  end
  return vim.split(res.stdout or '', '\n', { trimempty = true })
end

local function markdown_todos_picker(opts)
  opts = opts or {}
  local cwd = vim.fs.normalize(opts.cwd or vim.fn.getcwd())
  local real_cwd = vim.uv.fs_realpath(cwd) or cwd
  local home = vim.fs.normalize(vim.env.HOME or '~')
  local real_home = vim.uv.fs_realpath(home) or home
  if real_cwd == '/' or real_cwd == real_home then
    vim.notify('MarkdownTodos: refusing to search in ' .. cwd, vim.log.levels.ERROR)
    return
  end

  local days = opts.days
  if days == nil then
    days = 5
  end

  local picker_opts = {
    title = days and days > 0 and ('Markdown Todos (%dd)'):format(days) or 'Markdown Todos',
    cwd = cwd,
    search = [[^\s*[-*+]\s*\[ \]\s+\S]],
    regex = true,
    live = false,
    supports_live = false,
  }

  if days and days > 0 then
    local files, err = recent_markdown_files(cwd, days)
    if not files then
      vim.notify('MarkdownTodos: find failed: ' .. (err or ''), vim.log.levels.ERROR)
      return
    end
    if #files == 0 then
      vim.notify(('No markdown files modified in the last %d days'):format(days), vim.log.levels.INFO)
      return
    end
    picker_opts.dirs = files
    picker_opts.transform = function(item)
      item.cwd = cwd
    end
  else
    picker_opts.glob = '*.md'
  end

  require('snacks').picker.grep(vim.tbl_deep_extend('force', picker_opts, opts))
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
    'junyixu/snacks.nvim',
    priority = 1000,
    lazy = false,
    keys = {
      {
        '<leader>fh',
        function()
          require('snacks').picker.help()
        end,
        desc = '[F]ind [H]elp',
      },
      {
        '<leader>fk',
        function()
          require('snacks').picker.keymaps()
        end,
        desc = '[F]ind [K]eymaps',
      },
      {
        '<leader>ff',
        function()
          require('snacks').picker.files()
        end,
        desc = '[F]ind [F]iles',
      },
      {
        '<leader>fs',
        function()
          require('snacks').picker()
        end,
        desc = '[F]ind [S]elect Picker',
      },
      {
        '<leader>fw',
        function()
          require('snacks').picker.grep_word()
        end,
        desc = '[F]ind current [W]ord',
      },
      {
        '<leader>fg',
        function()
          require('snacks').picker.grep()
        end,
        desc = '[F]ind by [G]rep',
      },
      {
        '<leader>fd',
        function()
          require('snacks').picker.diagnostics()
        end,
        desc = '[F]ind [D]iagnostics',
      },
      {
        '<leader>fr',
        function()
          require('snacks').picker.resume()
        end,
        desc = '[F]ind [R]esume',
      },
      {
        '<leader>f.',
        function()
          require('snacks').picker.recent()
        end,
        desc = '[F]ind Recent Files ("." for repeat)',
      },
      {
        '<leader><leader>',
        function()
          require('snacks').picker.buffers()
        end,
        desc = '[ ] Find existing buffers',
      },

      {
        '<leader>/',
        function()
          require('snacks').picker.lines()
        end,
        desc = '[/] Fuzzily search in current buffer',
      },
      {
        '<leader>f/',
        function()
          require('snacks').picker.grep_buffers()
        end,
        desc = '[F]ind [/] in Open Files',
      },

      {
        '<leader>fn',
        function()
          require('snacks').picker.files { cwd = vim.fn.stdpath 'config' }
        end,
        desc = '[F]ind [N]eovim files',
      },
      {
        '<leader>fp',
        function()
          require('snacks').picker.files { cwd = vim.fs.joinpath(vim.fn.stdpath 'data', 'lazy') }
        end,
        desc = '[F]ind Neovim [P]lug files',
      },
      {
        '<leader>ft',
        tabs_picker,
        desc = '[F]ind [T]abs (fuzzy)',
      },
      {
        '<leader>fT',
        function()
          markdown_todos_picker()
        end,
        desc = '[F]ind Markdown [T]odos',
      },
      {
        '<leader>fN',
        function()
          require('snacks').picker.notifications()
        end,
        desc = '[F]ind [N]otification history',
      },
      {
        '<leader>fm',
        function()
          require('snacks').picker.marks()
        end,
        desc = '[F]ind [M]arks',
      },
      {
        '<leader>te',
        function()
          -- ~/.local/share/nvim/lazy/snacks.nvim/doc/snacks.nvim-explorer.txt:19
          require('snacks').explorer.open()
        end,
        desc = '[T]oggle [E]xplorer',
      },
      { '<localleader>p', peek_math, desc = '[P]eek math image once' },
      { '<leader>tp', toggle_math, desc = '[T]oggle math [P]review' },
    },
    init = function()
      vim.api.nvim_create_user_command('Marks', function()
        require('snacks').picker.marks()
      end, { desc = 'Fuzzy search marks (snacks picker)' })
      vim.api.nvim_create_user_command('MarkdownTodos', function(cmd_opts)
        local days = cmd_opts.args ~= '' and tonumber(cmd_opts.args) or 5
        if not days then
          vim.notify('MarkdownTodos: expected number of days (0 for all)', vim.log.levels.WARN)
          return
        end
        markdown_todos_picker { days = days }
      end, { nargs = '?', desc = 'Fuzzy search unfinished Markdown todos in cwd (default: last 5 days, 0 for all)' })
    end,
    ---@type snacks.Config
    opts = {
      -- your configuration comes here
      -- or leave it empty to use the default settings
      -- refer to the configuration section below
      bigfile = { enabled = false },
      dashboard = { enabled = false },
      explorer = { enabled = true },
      indent = { enabled = false },
      input = { enabled = true },
      picker = {
        enabled = true,
        ---@type snacks.picker.matcher.Config
        matcher = {
          frecency = true, -- frecency bonus
        },
        actions = {
          confirm = terminal_aware_jump,
          jump = terminal_aware_jump,
        },
        sources = {
          buffers = {
            transform = buffers_transform,
            jump = { reuse_win = true },
          },
        },
      },
      notifier = {
        enabled = true,
        timeout = 3000,
      },
      quickfile = { enabled = false },
      scope = { enabled = false },
      scroll = { enabled = false },
      statuscolumn = { enabled = false },
      image = {
        enabled = vim.g.snacks_image_enabled,
        math = {
          enabled = math_always, -- 默认值见文件上方的 math_always
          -- in the templates below, `${header}` comes from any section in your document,
          -- between a start/end header comment. Comment syntax is language-specific.
          -- * start comment: `// snacks: header start`
          -- * end comment:   `// snacks: header end`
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
            -- for latex documents, the doc packages are included automatically,
            -- but you can add more packages here. Useful for markdown documents.
            packages = { 'amsmath', 'amssymb', 'mathrsfs','amsfonts', 'amscd', 'mathtools', 'braket' },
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
          -- enable image viewer for documents
          -- a treesitter parser must be available for the enabled languages.
          enabled = true,
          -- render the image inline in the buffer
          -- if your env doesn't support unicode placeholders, this will be disabled
          -- takes precedence over `opts.float` on supported terminals
          float = true,
          inline = false,
          max_width = 100,
          max_height = 60,
        },
      },
      words = { enabled = false },
    },
  },
}
