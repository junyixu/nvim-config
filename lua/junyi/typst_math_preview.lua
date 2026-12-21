-- 把光标下的 typst 公式固定显示在窗口右上角: 边改边刷新, 光标移到别的公式时跟着切换, 再按一次关闭.
-- 渲染沿用 snacks.image 的转换流程, 模板 / header / 缓存都和 <localleader>p 共用
local M = {}

---@class TypstMathPreview
---@field win integer 公式所在的窗口
---@field buf integer 公式所在的 buffer
---@field pos [integer, integer] 公式开头的位置, (1,1)-indexed
---@field src? string 当前公式对应的 .typ 文件, 文件名取自内容的 hash
---@field busy? boolean 正在转换
---@field float? integer 浮窗
---@field size? [integer, integer] 浮窗的宽和高
---@field has_img? boolean 浮窗里是图片, 而不是报错

local state ---@type TypstMathPreview?

--- 原窗口还显示着原来的 buffer, 并且浮窗没被别人关掉 (比如 :only)
---@param s TypstMathPreview
local function is_valid(s)
  return vim.api.nvim_win_is_valid(s.win)
    and vim.api.nvim_win_get_buf(s.win) == s.buf
    and (not s.float or vim.api.nvim_win_is_valid(s.float))
end

--- 光标所在的公式, 嵌套时取最外层
local function math_at_cursor()
  local parser = assert(vim.treesitter.get_parser(0, 'typst'))
  parser:parse()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  -- 插入模式下光标可能紧跟在结尾的 $ 之后, 所以再看一下左边那一格
  for _, c in ipairs { col, col - 1 } do
    local node = c >= 0 and parser:named_node_for_range { row, c, row, c + 1 } or nil
    local found
    while node do
      found = node:type() == 'math' and node or found
      node = node:parent()
    end
    if found then
      return found
    end
  end
end

--- 套上 snacks 的模板写进缓存目录, 返回文件路径
local function write_src(buf, node)
  local image = require('snacks').image
  local math = image.config.math
  local enabled = math.enabled
  math.enabled = true -- 关闭时 _img 会忽略公式; _img 是同步的, 临时打开不会影响 snacks 自己的 hover
  local ok, img = pcall(image.doc._img, {
    buf = buf,
    lang = 'typst',
    meta = { ['image.ext'] = 'math.typ' },
    content = { node = node, meta = {} },
  })
  math.enabled = enabled
  return assert(ok and img, img).src
end

--- 默认放右上角; 会盖住公式或光标时改放右下角
---@param s TypstMathPreview
---@return vim.api.keyset.win_config
local function float_config(s)
  local width, height = unpack(s.size)
  local win_top = vim.api.nvim_win_get_position(s.win)[1]
  local cursor = vim.api.nvim_win_get_cursor(s.win)
  local last = vim.api.nvim_buf_line_count(s.buf)
  local at_top = true
  for _, pos in ipairs { s.pos, { cursor[1], cursor[2] + 1 } } do
    local row = vim.fn.screenpos(s.win, math.min(pos[1], last), pos[2]).row -- 不在屏幕上时为 0
    if row > 0 and row - win_top <= height + 2 then
      at_top = false
    end
  end
  return {
    relative = 'win',
    win = s.win,
    anchor = at_top and 'NE' or 'SE',
    row = at_top and 0 or vim.api.nvim_win_get_height(s.win),
    col = vim.api.nvim_win_get_width(s.win),
    width = width,
    height = height,
  }
end

--- 用新浮窗换掉旧的. 两步之间不会重绘, 所以不闪
---@param s TypstMathPreview
local function open_float(s, buf, width, height)
  local old = s.float
  s.size = { width, height }
  local config = vim.tbl_extend('error', float_config(s), {
    style = 'minimal',
    border = 'rounded',
    focusable = false,
    noautocmd = true,
    zindex = 45,
  })
  s.float = vim.api.nvim_open_win(buf, false, config)
  vim.wo[s.float].winblend = 0 -- 图片 id 编码在前景色里, 混色会让图片显示不出来
  if old and vim.api.nvim_win_is_valid(old) then
    vim.api.nvim_win_close(old, true)
  end
end

local function scratch_buf()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe' -- 浮窗关掉就 wipe, snacks 会随之清理图片
  return buf
end

---@param s TypstMathPreview
local function show_image(s, src)
  local image = require('snacks').image
  local doc = image.config.doc
  local buf = scratch_buf()
  local opened = false
  image.placement.new(buf, src, {
    conceal = true, -- 让图片从第一行开始画, 否则第一行是空的
    max_width = math.max(1, math.min(doc.max_width, vim.api.nvim_win_get_width(s.win) - 2)),
    max_height = math.max(1, math.min(doc.max_height, math.floor(vim.api.nvim_win_get_height(s.win) / 2) - 2)),
    on_update_pre = function(placement)
      if opened then
        return
      end
      opened = true
      if state ~= s or not is_valid(s) then
        vim.schedule(function()
          pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end)
        return
      end
      local loc = placement:state().loc
      s.has_img = true
      open_float(s, buf, loc.width, loc.height)
    end,
  })
end

--- 公式改到一半常常编译不过: 保留上一张图, 只把边框变红; 还没有图时才显示报错
---@param s TypstMathPreview
local function show_error(s, err)
  if s.has_img then
    vim.wo[s.float].winhighlight = 'FloatBorder:DiagnosticError'
    return
  end
  local msg = err:match 'error: [^\n]+' or vim.split(err, '\n')[1]
  local buf = scratch_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { msg })
  local width = math.min(vim.api.nvim_strwidth(msg), vim.api.nvim_win_get_width(s.win) - 2)
  open_float(s, buf, math.max(1, width), 1)
  vim.wo[s.float].winhighlight = 'FloatBorder:DiagnosticError,NormalFloat:DiagnosticError'
end

--- 同一时间只转换一个; 期间公式又变了, 就在结束后转换最新的
---@param s TypstMathPreview
local function render(s)
  if s.busy then
    return
  end
  s.busy = true
  local src = s.src
  local convert = require('snacks').image.convert.convert {
    src = src,
    on_done = vim.schedule_wrap(function(convert)
      s.busy = false
      if state ~= s or not is_valid(s) then
        return
      elseif s.src ~= src then
        render(s)
      elseif convert:error() then
        show_error(s, convert:error())
      else
        show_image(s, src)
      end
    end),
  }
  convert:run()
end

--- 光标不在公式上时保留原来的图
---@param s TypstMathPreview
local function refresh(s)
  if state ~= s or not is_valid(s) or vim.api.nvim_get_current_win() ~= s.win then
    return
  end
  local node = math_at_cursor()
  if node then
    local row, col = node:start()
    s.pos = { row + 1, col + 1 }
    local src = write_src(s.buf, node)
    if src ~= s.src then
      s.src = src
      render(s)
    end
  end
  if s.float then
    vim.api.nvim_win_set_config(s.float, float_config(s))
  end
end

function M.close()
  local s = state
  if not s then
    return
  end
  state = nil
  vim.api.nvim_del_augroup_by_name 'TypstMathPreview'
  if s.float and vim.api.nvim_win_is_valid(s.float) then
    vim.api.nvim_win_close(s.float, true)
  end
end

function M.toggle()
  local win = vim.api.nvim_get_current_win()
  local same_win = state and state.win == win
  M.close()
  if same_win then
    return
  end
  if not math_at_cursor() then
    vim.notify('No math under cursor', vim.log.levels.INFO)
    return
  end

  local s = { win = win, buf = vim.api.nvim_get_current_buf(), pos = { 1, 1 } } ---@type TypstMathPreview
  state = s

  local group = vim.api.nvim_create_augroup('TypstMathPreview', { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI', 'TextChangedP', 'CursorMoved', 'CursorMovedI', 'WinScrolled' }, {
    desc = 'Refresh the pinned typst math preview',
    group = group,
    buffer = s.buf,
    callback = require('snacks').util.debounce(function()
      refresh(s)
    end, { ms = 100 }),
  })
  vim.api.nvim_create_autocmd({ 'BufEnter', 'WinClosed' }, {
    desc = 'Close the pinned typst math preview once its window or buffer is gone',
    group = group,
    callback = vim.schedule_wrap(function()
      if state == s and not is_valid(s) then
        M.close()
      end
    end),
  })
  refresh(s)
end

return M
