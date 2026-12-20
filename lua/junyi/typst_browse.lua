-- 单 tab 自动跟随的 Typst 预览（基于 tinymist LSP 的 browsing preview）
-- :TypstBrowse      启动预览，之后自动跟随当前 typst buffer；已启动时加 ! 重新打开浏览器 tab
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
local function focus(client, buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if focused[client.id] ~= path then
    focused[client.id] = path
    exec(client, 'focusMain', { path })
  end
end

-- 收到过 focusMain 的 tinymist 不再自行推断当前文件，因此预览关闭后仍要继续跟随，否则新打开的文件没有诊断
vim.api.nvim_create_autocmd('BufEnter', {
  group = vim.api.nvim_create_augroup('junyi_typst_browse', { clear = true }),
  callback = function(args)
    local client = get_client(args.buf)
    if client and focused[client.id] then
      focus(client, args.buf)
    end
  end,
})

---@param client vim.lsp.Client
local function start(client)
  focus(client, 0)
  exec(client, 'startDefaultPreview', {}, function(result)
    local url = 'http://' .. result.staticServerAddr
    urls[client.id] = url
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
  -- tinymist 把 character 当作 Unicode 码点数，既不是字节也不是 UTF-16
  local pos = vim.lsp.util.make_position_params(0, 'utf-32').position
  local target = { event = 'panelScrollTo', filepath = vim.api.nvim_buf_get_name(0), line = pos.line, character = pos.character }
  local function scroll()
    exec(client, 'scrollPreview', { TASK_ID, target })
  end

  if urls[client.id] then
    focus(client, 0)
    scroll()
    return
  end

  -- 首个大纲通知说明浏览器已连上；前端渲染出首帧之前会忽略滚动，再留 1 秒
  local event = 'tinymist/documentOutline'
  client.handlers[event] = function()
    client.handlers[event] = nil
    vim.defer_fn(scroll, 1000)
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
