local M = {}

---@class GitPrevCommit
---@field hash string
---@field subject string
---@field path string

local function ensure_fugitive()
  if vim.fn.exists '*FugitiveGitDir' == 0 then
    require('lazy').load { plugins = { 'vim-fugitive' } }
  end
end

---@return string? rev, string? rel_path
local function parse_current_blob()
  local parsed = vim.fn.FugitiveParse()
  local obj = parsed and parsed[1] or ''
  local rev, rel_path = obj:match '^(%x+):(.+)$'
  if rev and #rev >= 7 and rel_path then
    return rev, rel_path
  end
  return nil
end

---@param work_file string
---@param git_dir string
---@return boolean
local function is_work_file_dirty(work_file, git_dir)
  local work_buf = vim.fn.bufnr(work_file)
  if work_buf ~= -1 and vim.bo[work_buf].modified then
    return true
  end
  local real_file = vim.uv.fs_realpath(work_file) or work_file
  local res = vim.fn.FugitiveExecute({ 'status', '--porcelain', '--', real_file }, git_dir)
  return res.exit_status == 0 and vim.trim(table.concat(res.stdout or {}, '\n')) ~= ''
end

---@param git_dir string
---@param path_arg string
---@param limit integer
---@param start_rev? string
---@return GitPrevCommit[]?, string?
local function fetch_file_commits(git_dir, path_arg, limit, start_rev)
  local args = { '-c', 'core.quotepath=false', 'log', '--follow', '--name-only', '--format=%x1e%H%x1f%s', '-n', tostring(limit) }
  if start_rev then
    table.insert(args, start_rev)
  end
  table.insert(args, '--')
  table.insert(args, path_arg)

  local res = vim.fn.FugitiveExecute(args, git_dir)
  if res.exit_status ~= 0 then
    return nil, vim.trim(table.concat(res.stderr or {}, '\n'))
  end

  local commits = {}
  local cur
  for _, line in ipairs(res.stdout or {}) do
    if vim.startswith(line, '\x1e') then
      local hash, subject = line:sub(2):match '^([^\x1f]+)\x1f(.*)$'
      cur = hash and { hash = hash, subject = subject or '' } or nil
    elseif cur and not cur.path and line ~= '' then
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
    if c.hash == rev or vim.startswith(c.hash, rev) then
      return i
    end
  end
  return nil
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
---@param opts table
---@return integer?
local function parse_count(label, opts)
  local n = 1
  if opts.args and opts.args ~= '' then
    n = tonumber(opts.args)
  elseif opts.count and opts.count > 0 then
    n = opts.count
  end
  if not n or n < 1 or math.floor(n) ~= n then
    vim.notify(label .. ': expected a positive integer', vim.log.levels.WARN)
    return nil
  end
  return n
end

---@param label string
---@param delta integer positive = older, negative = newer
---@return { kind: 'commit', commit: GitPrevCommit, idx: integer, total: integer, work_file: string } | { kind: 'worktree', work_file: string } | nil
local function resolve_step(label, delta)
  ensure_fugitive()

  local cur_rev, rel_path = parse_current_blob()
  if not cur_rev then
    if vim.api.nvim_buf_get_name(0) == '' or vim.bo.buftype ~= '' then
      vim.notify(label .. ': current buffer is not a normal file', vim.log.levels.WARN)
      return nil
    end
    if delta <= 0 then
      vim.notify(label .. ': already at worktree file', vim.log.levels.INFO)
      return nil
    end
  end

  local git_dir = vim.fn.FugitiveGitDir()
  if git_dir == '' then
    vim.notify(label .. ': current file is not inside a git repository', vim.log.levels.WARN)
    return nil
  end

  local work_file = (cur_rev and vim.b.git_prev_work_file) or vim.fn.FugitiveReal()
  local has_work_file = work_file ~= '' and vim.uv.fs_stat(work_file) ~= nil
  local dirty = has_work_file and is_work_file_dirty(work_file, git_dir) or false
  local limit = math.max(200, math.abs(delta) + 50)

  local commits, err, cur_idx
  if has_work_file then
    commits, err = fetch_file_commits(git_dir, vim.uv.fs_realpath(work_file) or work_file, limit)
    if commits then
      cur_idx = cur_rev and find_commit_index(commits, cur_rev) or (dirty and 0 or 1)
    end
  end

  if cur_rev and not cur_idx then
    commits, err = fetch_file_commits(git_dir, rel_path, limit, cur_rev)
    if commits then
      cur_idx = find_commit_index(commits, cur_rev) or 1
      has_work_file = false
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
  local worktree_cutoff = dirty and 0 or 1

  if next_idx <= worktree_cutoff then
    if has_work_file then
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

---@param mode 'diff' | 'edit'
---@param label string
---@param delta integer
local function open_step(mode, label, delta)
  local res = resolve_step(label, delta)
  if not res then
    return
  end

  if res.kind == 'worktree' then
    vim.cmd('edit ' .. vim.fn.fnameescape(res.work_file))
    vim.notify(label .. ': returned to worktree file', vim.log.levels.INFO)
    return
  end

  local rev = ('%s:%s'):format(res.commit.hash, res.commit.path)
  vim.cmd((mode == 'diff' and 'Gvdiffsplit ' or 'Gedit ') .. vim.fn.fnameescape(rev))

  if vim.api.nvim_buf_get_name(0):match '^fugitive://' then
    vim.b.git_prev_work_file = res.work_file
    M.attach_blob_keymaps(0)
  end

  local verb = mode == 'diff' and 'diffing against' or 'opened'
  vim.notify(('%s: %s %s [%d/%d] (%s)'):format(label, verb, res.commit.hash:sub(1, 7), res.idx, res.total, res.commit.subject), vim.log.levels.INFO)
end

---@param opts table
function M.diff_prev(opts)
  local n = parse_count('GdiffPrev', opts)
  if n then
    open_step('diff', 'GdiffPrev', n)
  end
end

---@param opts table
function M.edit_prev(opts)
  local n = parse_count('GeditPrev', opts)
  if n then
    open_step('edit', 'GeditPrev', n)
  end
end

---@param delta integer
function M.step(delta)
  open_step('edit', 'GeditPrev', delta)
end

return M
