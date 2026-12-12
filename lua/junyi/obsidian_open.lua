-- 在 Obsidian 中打开当前笔记，并滚动到光标所在行（Neovim 编辑 + Obsidian 预览）
--
-- 依赖 Obsidian 自带的 CLI（`obsidian` 命令，设置 → General → CLI）。
--   1. 往上找 .obsidian 目录确定 vault 根目录，vault 名取根目录 basename
--   2. `obsidian vault=<name> eval code=...`：在最近使用的 leaf 里打开文件（复用当前 tab），
--      并把目标行滚动到屏幕中央。setEphemeralState / applyScroll 在阅读模式下时灵时不灵，
--      所以阅读模式直接根据渲染器的 section 高度计算并设置 scrollTop；编辑模式用
--      editor.scrollIntoView(range, true) 居中。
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
  -- vim.json.encode 生成合法的 JS 字符串字面量；整段代码保持单行且不含反斜杠，
  -- 避免 CLI 把 `\n` / `\t` 转义成换行和制表符
  return table.concat({
    'const sleep = ms => new Promise(r => setTimeout(r, ms));',
    ('const L = %d;'):format(line),
    ('const f = app.vault.getAbstractFileByPath(%s);'):format(vim.json.encode(rel_path)),
    "if (!f) return 'ERR: file not indexed';",
    'const leaf = app.workspace.getMostRecentLeaf();',
    'if (leaf.view?.file?.path !== f.path) await leaf.openFile(f);',
    'const v = leaf.view;',
    -- 编辑模式（source / live preview）：CodeMirror 自带居中滚动
    "if (v.getMode() === 'source') {",
    '  const pos = { line: L, ch: 0 };',
    '  v.editor.setCursor(pos); v.editor.scrollIntoView({ from: pos, to: pos }, true);',
    "  return 'OK';",
    '}',
    -- 阅读模式：等渲染器算出各 section 高度
    'const r = v.previewMode.renderer, s = r.previewEl;',
    'for (let k = 0; k < 40 && !r.sections.some(x => x.height > 0); k++) await sleep(50);',
    -- 找到包含目标行的 section，按行比例估计 section 内偏移
    'const secs = r.sections;',
    'const idx = secs.findIndex(x => x.end.line >= L);',
    "if (idx < 0) { s.scrollTop = s.scrollHeight; return 'OK'; }",
    'const sec = secs[idx];',
    'const frac = Math.min(Math.max((L - sec.start.line) / (sec.end.line - sec.start.line + 1), 0), 1);',
    -- 阅读模式是虚拟滚动：只有视口附近的 section 挂在 DOM 上，其余高度在渲染前只是估计值。
    -- 因此反复迭代：以一个已挂载的 section 为锚点取真实位置，加上锚点到目标之间的高度，
    -- 算出目标行的文档坐标并滚到中央；目标 section 渲染后位置稳定（偏差 < 2px）即停止
    'for (let k = 0; k < 20; k++) {',
    '  let a = sec.el?.isConnected ? idx : secs.findIndex(x => x.height > 0 && x.el?.isConnected);',
    '  if (a < 0) a = 0;',
    '  const anchorY = secs[a].el?.isConnected ? secs[a].el.getBoundingClientRect().top - s.getBoundingClientRect().top + s.scrollTop : 0;',
    '  let y = anchorY;',
    '  if (a <= idx) { for (let j = a; j < idx; j++) y += secs[j].height; } else { for (let j = idx; j < a; j++) y -= secs[j].height; }',
    '  const h = sec.el?.isConnected ? sec.el.offsetHeight : sec.height;',
    '  const want = Math.max(0, y + frac * h - s.clientHeight / 2);',
    '  const stable = Math.abs(want - s.scrollTop) < 2;',
    '  if (stable && a === idx) break;',
    '  const before = s.scrollTop; s.scrollTop = want;',
    '  if (a === idx && s.scrollTop === before) break;',
    '  await sleep(100);',
    '}',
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
