-- blog.jyxu.tech 笔记工具
-- toggle:   在中英文版本之间切换 .../zh/<key>.typ <-> .../en/<key>.typ
-- template: 新建笔记时填入 front matter (自动命令在 config/templates.lua)
local M = {}

local other = { zh = 'en', en = 'zh' }

local function warn(msg)
  vim.notify(msg, vim.log.levels.WARN, { title = 'blog-lang' })
end

--- 只看最后两级: <lang>/<key>.typ
---@return string? root
---@return string? lang
---@return string? file
local function parse(path)
  local root, lang, file = path:match '^(.*/blog%.jyxu%.tech/.*)/(%a%a)/([^/]+%.typ)$'
  if root and other[lang] then
    return root, lang, file
  end
end

function M.toggle()
  local root, lang, file = parse(vim.api.nvim_buf_get_name(0))
  if not root then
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

--- 给空的笔记 buffer 填入 front matter, 已有内容时不动
---@param buf integer
function M.template(buf)
  local root, lang, file = parse(vim.api.nvim_buf_get_name(buf))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, 2, false)
  if not root or #lines > 1 or lines[1] ~= '' then
    return
  end

  local key = file:gsub('%.typ$', '')
  -- heat-equation -> Heat Equation
  local title = key:gsub('%-', ' '):gsub('%f[%w]%l', string.upper)

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    '#import "../../../typ/templates/blog.typ": *',
    '#import "../../../typ/packages/physica.typ": *',
    ('#show: %s.with('):format(lang == 'zh' and 'main-zh' or 'main'),
    ('  title: "%s",'):format(title),
    '  desc: [],',
    ('  date: "%s",'):format(os.date '%Y-%m-%d'),
    '  tags: (blog-tags.math,),',
    ('  lang: "%s",'):format(lang),
    ('  translationKey: "%s",'):format(key),
    '  reviewed: false,',
    ')',
    '',
    '',
  })
  vim.cmd '$'
end

return M
