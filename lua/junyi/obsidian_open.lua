-- 在 Obsidian 中打开当前笔记，并滚动到光标所在行（Neovim 编辑 + Obsidian 预览）
--
-- 依赖 Obsidian 自带的 CLI（`obsidian` 命令，设置 → General → CLI）。
--   1. 往上找 .obsidian 目录确定 vault 根目录，vault 名取根目录 basename
--   2. `obsidian vault=<name> eval code=...`：在最近使用的 leaf 里打开文件（复用当前 tab），
--      再用 setEphemeralState({ line }) 滚动。openFile 的 eState 在首次加载时会被重置，
--      所以等文件加载完再单独设置一次。
--   3. 目标 vault 尚未打开时，CLI 会先打开该 vault 窗口，但窗口加载完成前 eval 会报
--      `Command "eval" not found`，因此按固定间隔重试。

local M = {}

local MAX_TRIES = 10
local RETRY_MS = 700

---@param msg string
---@param level? integer
local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'Obsidian' })
end

---@param rel_path string vault 内相对路径
---@param line integer 0-based 行号
---@return string
local function build_js(rel_path, line)
  -- vim.json.encode 生成合法的 JS 字符串字面量；整段代码保持单行，
  -- 避免 CLI 把 `\n` / `\t` 转义成换行和制表符
  return table.concat({
    ('const f = app.vault.getAbstractFileByPath(%s);'):format(vim.json.encode(rel_path)),
    "if (!f) return 'ERR: file not indexed';",
    'const leaf = app.workspace.getMostRecentLeaf();',
    'if (leaf.view?.file?.path !== f.path) await leaf.openFile(f);',
    'await new Promise(r => setTimeout(r, 300));',
    ('leaf.setEphemeralState({ line: %d });'):format(line),
    "return 'OK';",
  }, ' ')
end

---@param cmd string[]
---@param tries integer
local function run(cmd, tries)
  vim.system(cmd, { text = true }, function(res)
    local out = (res.stdout or '') .. (res.stderr or '')
    vim.schedule(function()
      if out:find '=> OK' then
        return
      end
      -- vault 窗口仍在加载
      if out:find 'not found' and not out:find 'ERR:' and tries < MAX_TRIES then
        vim.defer_fn(function()
          run(cmd, tries + 1)
        end, RETRY_MS)
        return
      end
      notify('打开失败:\n' .. vim.trim(out), vim.log.levels.ERROR)
    end)
  end)
end

function M.open()
  if vim.fn.executable 'obsidian' == 0 then
    notify('找不到 obsidian CLI（设置 → General → 启用 CLI）', vim.log.levels.ERROR)
    return
  end

  local file = vim.api.nvim_buf_get_name(0)
  if file == '' then
    notify('当前 buffer 没有对应文件', vim.log.levels.WARN)
    return
  end
  file = vim.fs.normalize(vim.uv.fs_realpath(file) or file)

  local root = vim.fs.root(file, '.obsidian')
  if not root then
    notify('当前文件不在任何 Obsidian vault 中', vim.log.levels.WARN)
    return
  end
  root = vim.fs.normalize(vim.uv.fs_realpath(root) or root)

  if vim.bo.modified then
    notify('buffer 尚未保存，Obsidian 显示的是磁盘上的版本', vim.log.levels.WARN)
  end

  local rel = file:sub(#root + 2)
  local line = vim.api.nvim_win_get_cursor(0)[1] - 1
  local cmd = { 'obsidian', 'vault=' .. vim.fs.basename(root), 'eval', 'code=' .. build_js(rel, line) }
  run(cmd, 1)
end

return M
