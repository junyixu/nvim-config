-- gf 增强: 光标下文件名含 URL 编码 (如 %20 表示空格) 时先解码再查找
--   1. 取 <cfile>，若含 %XX 转义则解码 (my%20note.md -> my note.md)，并去掉 file:// 前缀
--   2. 用 findfile() 按 'path' / 'suffixesadd' 查找解码后的文件，找到就 :edit
--   3. 不含转义或解码后仍找不到时回退到内置 gf (保留其原有报错与行为)
local M = {}

---@param s string
---@return string
local function url_decode(s)
  return (s:gsub('%%(%x%x)', function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

--- 尝试按解码后的文件名打开，成功返回 true
---@return boolean
function M.try_open_decoded()
  local cfile = vim.fn.expand '<cfile>'
  if not cfile:find '%%%x%x' then
    return false
  end

  local name = url_decode((cfile:gsub('^file://', '')))
  if name:sub(1, 1) == '~' then
    name = vim.fs.normalize(name) -- 只展开 ~，避免 expand() 把 % / # 当作当前/交替文件名
  end
  local found = vim.fn.findfile(name, vim.o.path)
  if found == '' then
    return false
  end

  vim.cmd "normal! m'"
  local ok, err = pcall(vim.cmd.edit, vim.fn.fnameescape(found))
  if not ok then
    vim.notify(err, vim.log.levels.ERROR)
  end
  return true
end

--- gf: 先尝试 URL 解码后的文件名，否则回退内置 gf
function M.gf()
  if M.try_open_decoded() then
    return
  end
  local ok, err = pcall(vim.cmd.normal, { args = { 'gf' }, bang = true })
  if not ok then
    vim.notify((tostring(err):gsub('^.-(E%d+:)', '%1')), vim.log.levels.ERROR)
  end
end

return M
