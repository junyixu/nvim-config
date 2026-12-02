-- Markdown [[wikilink]] 跳转与新建:
-- 光标在 [[目标|别名]] / [[目标#标题]] 内按 gf 时:
--   1. 以 .marksman.toml / .obsidian 为 vault 根目录解析目标路径 (找不到则用当前文件目录)
--   2. 文件已存在则直接打开 (有 #标题 则顺带跳到对应标题行)
--   3. 文件不存在则自动创建父目录并用 :edit 打开新 .md 文件 (可触发 BufNewFile 模板)
-- 光标不在 [[...]] 内时返回 false, 交给内置 gf.
local M = {}

local function is_file(path)
  local st = vim.uv.fs_stat(path)
  return st ~= nil and st.type == 'file'
end

local function has_md_ext(name)
  return name:lower():sub(-3) == '.md'
end

--- 解析光标所在的 [[...]]，返回 target, heading；不在 wikilink 内则返回 nil
local function wikilink_at_cursor()
  local line = vim.api.nvim_get_current_line()
  local pos = vim.api.nvim_win_get_cursor(0)[2] + 1 -- 1-based byte index
  local init = 1

  while true do
    local s, e, raw = line:find('%[%[([^%[%]]-)%]%]', init)
    if not s then
      return nil
    end
    if s <= pos and pos <= e then
      local link = raw:gsub('|.*$', '')
      local target, heading = link:match '^([^#]*)#?(.*)$'
      return vim.trim(target or ''), vim.trim(heading or '')
    end
    init = e + 1
  end
end

--- vault 根目录: 往上找 .marksman.toml 或 .obsidian，找不到则用当前文件所在目录
function M.root(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local fallback = name ~= '' and vim.fs.dirname(name) or vim.uv.cwd()
  return vim.fs.root(buf, { '.marksman.toml', '.obsidian' }) or fallback
end

--- 在 vault 内递归查找同名文件 (跳过以 '.' 开头的隐藏目录如 .obsidian / .trash)
local function find_in_vault(dir, filename)
  for name, kind in vim.fs.dir(dir) do
    if kind == 'file' or kind == 'link' then
      if name == filename then
        return vim.fs.joinpath(dir, name)
      end
    elseif kind == 'directory' and name:sub(1, 1) ~= '.' then
      local found = find_in_vault(vim.fs.joinpath(dir, name), filename)
      if found then
        return found
      end
    end
  end
end

--- 解析 wikilink 目标路径，返回 path, exists
local function resolve_path(buf, target)
  local root = M.root(buf)
  local cur_name = vim.api.nvim_buf_get_name(buf)
  local cur_dir = cur_name ~= '' and vim.fs.dirname(cur_name) or root

  local is_rel = target:match '^%.%.?/' ~= nil
  local base = is_rel and cur_dir or root

  local exact = vim.fs.joinpath(base, target)
  if is_file(exact) then
    return exact, true
  end

  local with_md = has_md_ext(target) and exact or (exact .. '.md')
  if with_md ~= exact and is_file(with_md) then
    return with_md, true
  end

  if not is_rel and not target:find '[/\\]' then
    local md_name = has_md_ext(target) and target or (target .. '.md')
    local found = find_in_vault(root, md_name)
    if found then
      return found, true
    end
    if md_name ~= target then
      found = find_in_vault(root, target)
      if found then
        return found, true
      end
    end
  end

  return with_md, false
end

local function jump_to_heading(heading)
  if heading == '' or heading:sub(1, 1) == '^' then
    return
  end
  local want = heading:lower()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for i, line in ipairs(lines) do
    local text = line:match '^#+%s+(.-)%s*$'
    if text and text:lower() == want then
      vim.api.nvim_win_set_cursor(0, { i, 0 })
      vim.cmd 'normal! zv'
      return
    end
  end
end

--- 光标在 [[...]] 上就打开 (不存在则创建) 并返回 true；否则返回 false
function M.follow()
  local target, heading = wikilink_at_cursor()
  if not target then
    return false
  end

  -- 同文件标题跳转 [[#Heading]]
  if target == '' then
    if heading ~= '' then
      vim.cmd "normal! m'"
      jump_to_heading(heading)
      return true
    end
    return false
  end

  local buf = vim.api.nvim_get_current_buf()
  local path, exists = resolve_path(buf, target)

  if not exists then
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
  end

  vim.cmd "normal! m'"
  local ok, err = pcall(vim.cmd.edit, vim.fn.fnameescape(path))
  if not ok then
    vim.notify(err, vim.log.levels.ERROR)
    return true
  end

  if exists and heading ~= '' then
    jump_to_heading(heading)
  end
  return true
end

return M
