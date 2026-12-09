local M = {}

---@class GitPrevCommit
---@field hash string
---@field subject string
---@field path string

---@param git_dir string
---@param path_arg string
---@param limit integer
---@param start_rev? string
---@return GitPrevCommit[]?, string?
local function fetch_file_commits(git_dir, path_arg, limit, start_rev)
  local args = { '-c', 'core.quotepath=false', 'log', '--follow', '--name-only', '--format=%H%x1f%s', '-n', tostring(limit) }
  if start_rev then
    table.insert(args, start_rev)
  end
  vim.list_extend(args, { '--', path_arg })

  local res = vim.fn.FugitiveExecute(args, git_dir)
  if res.exit_status ~= 0 then
    return nil, vim.trim(table.concat(res.stderr, '\n'))
  end

  -- Output per commit: "<hash>\x1f<subject>", "", "<path>"
  local commits, cur = {}, nil
  for _, line in ipairs(res.stdout) do
    local hash, subject = line:match '^(%x+)\x1f(.*)$'
    if hash then
      cur = { hash = hash, subject = subject }
    elseif cur and line ~= '' then
      cur.path = line
      table.insert(commits, cur)
      cur = nil
    end
  end
  return commits
end

---@param commits GitPrevCommit[]
---@param rev string
---@return integer?
local function find_commit_index(commits, rev)
  for i, c in ipairs(commits) do
    if vim.startswith(c.hash, rev) then
      return i
    end
  end
end

---@param buf integer
function M.attach_blob_keymaps(buf)
  vim.keymap.set('n', '[v', function()
    M.step(vim.v.count1)
  end, { buffer = buf, desc = 'Git blob: older version of current file' })

  vim.keymap.set('n', ']v', function()
    M.step(-vim.v.count1)
  end, { buffer = buf, desc = 'Git blob: newer version (or worktree file)' })
end

---@param label string
---@param delta integer positive = older, negative = newer
---@return { kind: 'commit', commit: GitPrevCommit, idx: integer, total: integer, work_file: string } | { kind: 'worktree', work_file: string } | nil
local function resolve_step(label, delta)
  require('lazy').load { plugins = { 'vim-fugitive' } }

  -- FugitiveParse() gives "<sha>:<path>" for a commit blob; '' for worktree files, ":<n>:<path>" for stages
  local cur_rev, rel_path = vim.fn.FugitiveParse()[1]:match '^(%x%x%x%x%x%x%x+):(.+)$'

  local git_dir = vim.fn.FugitiveGitDir()
  if git_dir == '' then
    vim.notify(label .. ': current file is not inside a git repository', vim.log.levels.WARN)
    return nil
  end

  -- In a blob opened by us, b:git_prev_work_file keeps the current worktree name across renames
  local work_file = (cur_rev and vim.b.git_prev_work_file) or vim.fn.FugitiveReal()
  local real_file = work_file ~= '' and vim.uv.fs_realpath(work_file) or nil
  if not cur_rev and not real_file then
    vim.notify(label .. ': current buffer is not a file on disk', vim.log.levels.WARN)
    return nil
  end

  local dirty = real_file ~= nil
    and (vim.fn.getbufvar(work_file, '&modified') == 1 or vim.fn.FugitiveExecute({ 'diff', '--quiet', 'HEAD', '--', real_file }, git_dir).exit_status == 1)
  local limit = math.max(200, math.abs(delta) + 50)

  local commits, err, cur_idx
  if real_file then
    commits, err = fetch_file_commits(git_dir, real_file, limit)
    if commits then
      if cur_rev then
        cur_idx = find_commit_index(commits, cur_rev)
      else
        cur_idx = dirty and 0 or 1
      end
    end
  end

  -- Blob not on the worktree file's history (other branch, deleted file, ...): walk back from the blob itself
  if cur_rev and not cur_idx then
    commits, err = fetch_file_commits(git_dir, rel_path, limit, cur_rev)
    if commits then
      cur_idx = find_commit_index(commits, cur_rev) or 1
      real_file = nil
    end
  end

  if err then
    vim.notify(label .. ': git log failed: ' .. err, vim.log.levels.ERROR)
    return nil
  end
  if not commits or #commits == 0 then
    vim.notify(label .. ': no git history for current file', vim.log.levels.WARN)
    return nil
  end

  local next_idx = cur_idx + delta
  if next_idx <= (dirty and 0 or 1) then
    if real_file then
      return { kind = 'worktree', work_file = work_file }
    end
    vim.notify(label .. ': already at newest available commit', vim.log.levels.INFO)
    return nil
  end

  if next_idx > #commits then
    local msg = cur_rev and ('%s: already at oldest commit (%d commit(s) in file history)'):format(label, #commits)
      or ('%s: only %d commit(s) in file history; cannot go back %d version(s)'):format(label, #commits, delta)
    vim.notify(msg, cur_rev and vim.log.levels.INFO or vim.log.levels.WARN)
    return nil
  end

  return { kind = 'commit', commit = commits[next_idx], idx = next_idx, total = #commits, work_file = work_file }
end

---Run `fn`, which swaps the buffer in the current window, keeping that window in diff mode.
---@param fn fun()
local function keep_diff(fn)
  local win = vim.api.nvim_get_current_win()
  -- Without the flag, fugitive's BufWinLeave autocmd skips its tab-wide `diffoff!`
  local restore = vim.w[win].fugitive_diff_restore
  vim.w[win].fugitive_diff_restore = nil
  local view = vim.fn.winsaveview()
  local ok, err = pcall(fn)
  if vim.api.nvim_win_is_valid(win) then
    vim.w[win].fugitive_diff_restore = restore
    vim.api.nvim_win_call(win, function()
      -- 'diff' is remembered per (window, buffer), so the new buffer arrives without it
      vim.cmd 'diffthis'
      -- Keep roughly the same spot instead of jumping to line 1 (scrollbind would drag the other side along)
      view.lnum = math.min(view.lnum, vim.api.nvim_buf_line_count(0))
      vim.fn.winrestview(view)
    end)
  end
  if not ok then
    error(err, 0)
  end
end

---@param path string
---@return integer? win another window in the current tab showing `path`
local function find_other_win(path)
  local real = vim.uv.fs_realpath(path)
  local cur = vim.api.nvim_get_current_win()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
    if win ~= cur and name ~= '' and vim.uv.fs_realpath(name) == real then
      return win
    end
  end
end

-- A terminal cell is roughly twice as tall as it is wide
local CELL_ASPECT = 2

---Whether a window (or a new tab, for `:tab`) is wider than it is tall on screen, i.e. suits a side-by-side diff.
---@param mods string
---@return boolean
local function is_wide(mods)
  local w, h
  if mods:match '%f[%w]%d*tab%f[%W]' then
    w, h = vim.o.columns, vim.o.lines
  else
    w, h = vim.api.nvim_win_get_width(0), vim.api.nvim_win_get_height(0)
  end
  return w > h * CELL_ASPECT
end

---@param mode 'diff' | 'edit'
---@param label string
---@param delta integer
---@param mods? string command modifiers (`:vert`, `:hor`, `:tab`, ...) from the user command
---@param variant? 'v' | 'h' the `:Gv*` / `:Gh*` command variants, mirroring fugitive's Gvdiffsplit / Ghdiffsplit
local function open_step(mode, label, delta, mods, variant)
  local res = resolve_step(label, delta)
  if not res then
    return
  end

  mods = mods or ''
  local vertical = mods:match '%f[%w]vertical%f[%W]' ~= nil
  -- Like :Gvsplit, :GveditPrev (or :vert GeditPrev) opens the version in a new vertical split
  local split = mode == 'edit' and (vertical or variant == 'v')
  if split and not vertical then
    mods = 'vertical ' .. mods
  end
  -- Stepping inside a diff (e.g. [v after :GdiffPrev) keeps the diff with the other window(s)
  local in_diff = mode == 'edit' and not split and vim.wo.diff
  local run = in_diff and keep_diff or function(fn)
    fn()
  end

  if res.kind == 'worktree' then
    local other = in_diff and find_other_win(res.work_file)
    if other then
      -- Already shown next to us: drop the blob window (fugitive's BufWinLeave ends the diff)
      vim.cmd.close()
      vim.api.nvim_set_current_win(other)
    else
      run(function()
        vim.cmd(('%s %s %s'):format(mods, split and 'split' or 'edit', vim.fn.fnameescape(res.work_file)))
      end)
    end
    vim.notify(label .. ': returned to worktree file', vim.log.levels.INFO)
    return
  end

  -- [v / ]v come from the `User FugitiveBlob` autocmd (lua/config/autocmds.lua)
  local rev = ('%s:%s'):format(res.commit.hash, res.commit.path)
  local cmd
  if mode == 'diff' then
    -- v/h variants are fixed like fugitive's; plain GdiffPrev takes :vert / :hor, else the window's shape
    if not variant then
      if vertical then
        variant = 'v'
      elseif mods:match '%f[%w]horizontal%f[%W]' then
        variant = 'h'
      else
        variant = is_wide(mods) and 'v' or 'h'
      end
    end
    cmd = variant == 'v' and 'Gvdiffsplit' or 'Ghdiffsplit'
  else
    cmd = split and 'Gsplit' or 'Gedit'
  end
  run(function()
    vim.cmd(('%s %s %s'):format(mods, cmd, vim.fn.fnameescape(rev)))
  end)
  if vim.api.nvim_buf_get_name(0):match '^fugitive://' then
    vim.b.git_prev_work_file = res.work_file
  end

  local verb = mode == 'diff' and 'diffing against' or 'opened'
  vim.notify(('%s: %s %s [%d/%d] (%s)'):format(label, verb, res.commit.hash:sub(1, 7), res.idx, res.total, res.commit.subject), vim.log.levels.INFO)
end

---@param mode 'diff' | 'edit'
---@param label string
---@param variant? 'v' | 'h'
---@return fun(opts: table)
local function prev_command(mode, label, variant)
  return function(opts)
    local n = 1
    if opts.args ~= '' then
      n = tonumber(opts.args)
    elseif opts.count > 0 then
      n = opts.count
    end
    if not n or n < 1 or math.floor(n) ~= n then
      vim.notify(label .. ': expected a positive integer', vim.log.levels.WARN)
      return
    end
    open_step(mode, label, n, opts.mods, variant)
  end
end

M.diff_prev = prev_command('diff', 'GdiffPrev')
M.vdiff_prev = prev_command('diff', 'GvdiffPrev', 'v')
M.hdiff_prev = prev_command('diff', 'GhdiffPrev', 'h')
M.edit_prev = prev_command('edit', 'GeditPrev')
M.vedit_prev = prev_command('edit', 'GveditPrev', 'v')

---@param delta integer
function M.step(delta)
  open_step('edit', 'GeditPrev', delta)
end

return M
