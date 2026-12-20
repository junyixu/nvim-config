-- 单 tab 自动跟随的 Typst 预览（基于 tinymist LSP 的 browsing preview）
-- :TypstBrowse      启动预览，之后自动跟随当前 typst buffer；已启动时加 ! 重新打开浏览器 tab
--                   切换 buffer（等新文件编译完）或跳转（[[ ]] ]f G n <C-o> <C-t> 等）后自动滚动到光标
-- :TypstBrowseSync  将浏览器预览滚动到当前光标位置（未启动时自动启动并定位），默认绑定 <localleader>o
-- :TypstBrowseStop  关闭当前 tinymist client 上的浏览预览
local M = {}

local TASK_ID = 'default_preview' -- tinymist.startDefaultPreview 固定使用的 task id

---@type table<integer, string> client id -> 运行中的预览地址
local urls = {}
---@type table<integer, string> client id -> 最近一次 focusMain 的文件
local focused = {}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'typst-browse' })
end

---@param buf integer
---@return vim.lsp.Client?
local function get_client(buf)
  return vim.lsp.get_clients({ bufnr = buf, name = 'tinymist' })[1]
end

local function current_client()
  local client = get_client(0)
  if not client then
    notify('tinymist LSP not attached to current buffer', vim.log.levels.WARN)
  end
  return client
end

-- tinymist 按发送顺序处理命令，前后依赖的命令连续发送即可，不必嵌套回调
---@param client vim.lsp.Client
---@param command string
---@param args any[]
---@param on_success? fun(result: any)
local function exec(client, command, args, on_success)
  client:exec_cmd({ title = command, command = 'tinymist.' .. command, arguments = args }, nil, function(err, result)
    if err then
      notify(('%s failed: %s'):format(command, err.message), vim.log.levels.ERROR)
    elseif on_success then
      on_success(result)
    end
  end)
end

-- 每次 focusMain 都会触发重新编译，所以文件没变时不重复发送
---@param client vim.lsp.Client
---@param buf integer
---@return boolean changed
local function focus(client, buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if focused[client.id] ~= path then
    focused[client.id] = path
    exec(client, 'focusMain', { path })
    return true
  end
  return false
end

-- tinymist 只能定位到正文；光标在公式、函数名、标题的 = 或空行上时不会滚动，所以取光标处或其后最近的正文，
-- 后面没有正文时取最后一段
---@return integer row, integer col 从 0 开始，col 为字节
local function nearest_text()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  local parser = vim.treesitter.get_parser(0, 'typst', { error = false })
  if not parser then
    return row, col
  end
  local root = assert(parser:parse())[1]:root()
  local query = vim.treesitter.query.parse('typst', '(text) @text')
  for _, node in query:iter_captures(root, 0, row) do
    local start_row, start_col, end_row, end_col = node:range()
    if end_row > row or (end_row == row and end_col > col) then
      if start_row < row or (start_row == row and start_col <= col) then
        return row, col
      end
      return start_row, start_col
    end
  end
  local last_row, last_col = row, col
  for _, node in query:iter_captures(root, 0, 0, row + 1) do
    last_row, last_col = node:start()
  end
  return last_row, last_col
end

---@param client vim.lsp.Client
local function scroll_to_cursor(client)
  local row, col = nearest_text()
  local line = vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1]
  -- tinymist 把 character 当作 Unicode 码点数，既不是字节也不是 UTF-16
  local character = vim.str_utfindex(line, 'utf-32', col, false)
  local target = { event = 'panelScrollTo', filepath = vim.api.nvim_buf_get_name(0), line = row, character = character }
  exec(client, 'scrollPreview', { TASK_ID, target })
end

local FALLBACK_MS = 500 -- 一直没收到编译通知时，多久后直接滚动
local RENDER_MS = 100 -- compileSuccess 先于新文档推送到浏览器，留出推送时间再滚动

-- 切换文件后等编译完才执行的滚动，只保留最近一次
---@type { client: vim.lsp.Client, buf: integer, path: string, compiling: boolean? }?
local pending

local function flush(request)
  if pending ~= request then
    return
  end
  pending = nil
  if vim.api.nvim_get_current_buf() == request.buf and urls[request.client.id] and not request.client:is_stopped() then
    scroll_to_cursor(request.client)
  end
end

-- 此刻（BufEnter）光标可能还没恢复，预览也还是旧文件，所以推迟到 compileSuccess 再读光标并滚动
---@param client vim.lsp.Client
local function scroll_after_compile(client)
  local request = { client = client, buf = vim.api.nvim_get_current_buf(), path = vim.api.nvim_buf_get_name(0) }
  pending = request
  vim.defer_fn(function()
    if not request.compiling then
      flush(request)
    end
  end, FALLBACK_MS)
end

-- 需要 lsp/tinymist.lua 中 compileStatus = 'enable'
vim.lsp.handlers['tinymist/compileStatus'] = function(_, result, ctx)
  local request = pending
  -- result.path 相对于工作区根目录，如 /content/article/zh/foo.typ
  if not request or ctx.client_id ~= request.client.id or not vim.endswith(request.path, result.path) then
    return
  end
  if result.status == 'compiling' then
    request.compiling = true
  elseif result.status == 'compileSuccess' then
    vim.defer_fn(function()
      flush(request)
    end, RENDER_MS)
  elseif result.status == 'compileError' then
    pending = nil
  end
end

-- 让运行中的预览显示当前文件并滚动到光标
---@param client vim.lsp.Client
local function follow(client)
  if focus(client, 0) then
    scroll_after_compile(client)
  elseif not pending then
    scroll_to_cursor(client)
  end
end

local augroup = vim.api.nvim_create_augroup('junyi_typst_browse', { clear = true })

-- 收到过 focusMain 的 tinymist 不再自行推断当前文件，因此预览关闭后仍要继续跟随，否则新打开的文件没有诊断
vim.api.nvim_create_autocmd('BufEnter', {
  group = augroup,
  callback = function(args)
    local client = get_client(args.buf)
    if client and focused[client.id] and focus(client, args.buf) and urls[client.id] then
      scroll_after_compile(client)
    end
  end,
})

-- 当前窗口自上次检查后是否发生过跳转：写入 jumplist 的移动，或 <C-o> / <C-i>
-- 平时只比较 '' 标记，每次跳转都会更新它；只有连续的 <C-o> / <C-i> 不更新，这时才看 jumplist 下标。
-- 不能随意调用 getjumplist()：光标在最近一次跳转的出发行（即标记所在行）时，它会删掉那条记录，<C-o> 就回不去了
---@return boolean
local function jumped()
  local prev = vim.w.typst_browse_jump ---@type { mark: string, at_mark: boolean, lines: integer, idx: integer? }?
  local cursor, mark = vim.fn.line '.', vim.fn.getpos "''"
  local now = { mark = mark[2] .. ':' .. mark[3], at_mark = cursor == mark[2], lines = vim.fn.line '$' }

  local same_lines = prev ~= nil and prev.lines == now.lines -- 增删行会让标记平移，不算跳转
  local same_mark = same_lines and prev.mark == now.mark
  -- 从标记处再次起跳时标记不变（如刚打开文件、光标在首行），改看是否离开了一行以上
  local new_jump = same_lines and (not same_mark or (prev.at_mark and math.abs(cursor - mark[2]) > 1))

  -- 仍在 <C-o> / <C-i> 回溯途中：没有新的跳转，所以在标记所在行读取也是安全的
  local tracing = same_mark and not prev.at_mark and prev.idx ~= nil
  -- 标记所在行被删后 mark[2] 为 0，不知道出发行在哪，也不读取
  if tracing or (mark[2] > 0 and not now.at_mark and (prev == nil or new_jump or prev.at_mark or prev.idx)) then
    local list, idx = unpack(vim.fn.getjumplist())
    now.idx = idx < #list and idx or nil -- 仅在回溯途中有值
  end
  vim.w.typst_browse_jump = now
  return new_jump or (tracing and prev.idx ~= now.idx)
end

local JUMP_DEBOUNCE_MS = 100 -- 连续跳转（如一路按 n）时只滚动到最后停下的位置
local jump_timer = assert(vim.uv.new_timer())

-- 跳转没有专门的事件。TextChanged 只用来在增删行后更新基准
vim.api.nvim_create_autocmd({ 'CursorMoved', 'TextChanged' }, {
  group = augroup,
  pattern = '*.typ',
  callback = function(args)
    local client = get_client(args.buf)
    if not client or not urls[client.id] or not jumped() or pending then
      return
    end
    jump_timer:start(
      JUMP_DEBOUNCE_MS,
      0,
      vim.schedule_wrap(function()
        local current = get_client(0)
        if current and urls[current.id] then
          follow(current)
        end
      end)
    )
  end,
})

---@param client vim.lsp.Client
local function start(client)
  pending = nil
  focus(client, 0)
  exec(client, 'startDefaultPreview', {}, function(result)
    local url = 'http://' .. result.staticServerAddr
    urls[client.id] = url
    jumped() -- 记录基准
    vim.ui.open(url)
    notify('Typst browsing preview: ' .. url)
  end)
end

function M.start(opts)
  local client = current_client()
  if not client then
    return
  end
  local url = urls[client.id]
  if not url then
    start(client)
  elseif opts.bang then
    vim.ui.open(url)
  else
    notify('Preview already running at ' .. url .. ' (use :TypstBrowse! to reopen)')
  end
end

function M.sync()
  local client = current_client()
  if not client then
    return
  end
  if urls[client.id] then
    follow(client)
    return
  end

  -- 首个大纲通知说明浏览器已连上；前端渲染出首帧之前会忽略滚动，再留 1 秒
  local event = 'tinymist/documentOutline'
  client.handlers[event] = function()
    client.handlers[event] = nil
    vim.defer_fn(function()
      scroll_to_cursor(client)
    end, 1000)
  end
  start(client)
end

function M.stop()
  local client = current_client()
  if not client then
    return
  end
  urls[client.id] = nil
  exec(client, 'doKillPreview', { TASK_ID }, function()
    notify 'Typst browsing preview stopped'
  end)
end

return M
