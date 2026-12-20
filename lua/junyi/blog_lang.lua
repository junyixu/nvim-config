-- 在 blog.jyxu.tech 笔记的中英文版本之间切换
-- .../blog.jyxu.tech/.../zh/<key>.typ <-> .../blog.jyxu.tech/.../en/<key>.typ
local M = {}

local other = { zh = 'en', en = 'zh' }

local function warn(msg)
  vim.notify(msg, vim.log.levels.WARN, { title = 'blog-lang' })
end

function M.toggle()
  local path = vim.api.nvim_buf_get_name(0)
  -- 只看最后两级: <lang>/<key>.typ
  local root, lang, file = path:match '^(.*/blog%.jyxu%.tech/.*)/(%a%a)/([^/]+%.typ)$'
  if not root or not other[lang] then
    warn '当前文件不是 blog.jyxu.tech 的 zh/en 笔记'
    return
  end

  local target = vim.fs.joinpath(root, other[lang], file)
  if vim.fn.bufloaded(target) == 0 and not vim.uv.fs_stat(target) then
    warn('对应文件不存在: ' .. other[lang] .. '/' .. file)
    return
  end
  vim.cmd.edit { vim.fn.fnameescape(target), magic = { file = false, bar = false } }
end

return M
