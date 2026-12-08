local M = {}

---@class GitPrevCommit
---@field hash string
---@field subject string
---@field path string

---@class GitPrevState
---@field work_file string
---@field repo_root string

---@param name string
---@return string? git_dir, string? rev, string? rel_path
local function parse_fugitive_blob(name)
  local git_dir, rev, rel_path = name:match '^fugitive://(.-)//([^/]+)/(.+)$'
  if not git_dir or not rev or not rel_path then
    return nil
  end
  if not (rev:match '^%x+$' and #rev >= 7) then
    return nil
  end
  return git_dir, rev, rel_path
end

---@param work_file string
---@return boolean
local function is_work_file_dirty(work_file)
  local work_buf = vim.fn.bufnr(work_file)
  if work_buf ~= -1 and vim.bo[work_buf].modified then
    return true
  end
  local real_file = vim.uv.fs_realpath(work_file) or work_file
  local dir = vim.fn.fnamemodify(real_file, ':h')
  local base = vim.fn.fnamemodify(real_file, ':t')
  local status = vim.system({ 'git', 'status', '--porcelain', '--', base }, { cwd = dir, text = true }):wait()
  return status.code == 0 and vim.trim(status.stdout or '') ~= ''
end

---@param dir string
---@param path_arg string
---@param limit integer
---@param start_rev? string
---@return GitPrevCommit[]?, string?
local function fetch_file_commits(dir, path_arg, limit, start_rev)
  local cmd = {
    'git',
    '-c',
    'core.quotepath=false',
    'log',
    '--follow',
    '--name-only',
    '--format=%x1e%H%x1f%s',
    '-n',
    tostring(limit),
  }
  if start_rev then
    table.insert(cmd, start_rev)
  end
  table.insert(cmd, '--')
  table.insert(cmd, path_arg)

  local log = vim.system(cmd, { cwd = dir, text = true }):wait()
  if log.code ~= 0 then
    return nil, vim.trim(log.stderr or '')
  end

  local commits = {}
  for _, chunk in ipairs(vim.split(log.stdout or '', '\x1e', { plain = true, trimempty = true })) do
    local lines = vim.split(chunk, '\n', { plain = true, trimempty = true })
    local hash, subject = (lines[1] or ''):match '^([^\x1f]+)\x1f(.*)$'
    local path
    for i = 2, #lines do
      if lines[i] ~= '' then
        path = lines[i]
        break
      end
    end
    if hash and path then
      table.insert(commits, { hash = hash, subject = subject or '', path = path })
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

---@param git_dir string
---@return string?
local function resolve_repo_root_from_git_dir(git_dir)
  if vim.fn.exists '*FugitiveWorkTree' == 1 then
    local wt = vim.fn.FugitiveWorkTree()
    if wt and wt ~= '' then
      return wt
    end
  end
  if git_dir:match '/%.git$' then
    return git_dir:sub(1, -6)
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
---@return { kind: 'commit', commit: GitPrevCommit, idx: integer, total: integer, state: GitPrevState } | { kind: 'worktree', work_file: string } | nil
local function resolve_step(label, delta)
  local name = vim.api.nvim_buf_get_name(0)
  local git_dir, cur_rev, rel_path = parse_fugitive_blob(name)

  if cur_rev then
    ---@type GitPrevState?
    local saved = vim.b.git_prev_state
    local repo_root = (saved and saved.repo_root) or resolve_repo_root_from_git_dir(git_dir)
    if not repo_root then
      vim.notify(label .. ': cannot determine git worktree for current blob', vim.log.levels.WARN)
      return nil
    end

    local work_file = (saved and saved.work_file) or (repo_root .. '/' .. rel_path)
    local has_work_file = vim.uv.fs_stat(work_file) ~= nil
    local dirty = has_work_file and is_work_file_dirty(work_file) or false

    local commits, err
    local cur_idx
    if has_work_file then
      local real_file = vim.uv.fs_realpath(work_file) or work_file
      local dir = vim.fn.fnamemodify(real_file, ':h')
      local base = vim.fn.fnamemodify(real_file, ':t')
      commits, err = fetch_file_commits(dir, base, math.max(200, math.abs(delta) + 50))
      if commits then
        cur_idx = find_commit_index(commits, cur_rev)
      end
    end

    if not cur_idx then
      commits, err = fetch_file_commits(repo_root, rel_path, math.max(200, math.abs(delta) + 50), cur_rev)
      if not commits then
        vim.notify(label .. ': git log failed: ' .. (err or ''), vim.log.levels.ERROR)
        return nil
      end
      cur_idx = find_commit_index(commits, cur_rev) or 1
      has_work_file = false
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
      vim.notify(('%s: already at oldest commit (%d commit(s) in file history)'):format(label, #commits), vim.log.levels.INFO)
      return nil
    end

    return {
      kind = 'commit',
      commit = commits[next_idx],
      idx = next_idx,
      total = #commits,
      state = { work_file = work_file, repo_root = repo_root },
    }
  end

  if name == '' or vim.bo.buftype ~= '' then
    vim.notify(label .. ': current buffer is not a normal file', vim.log.levels.WARN)
    return nil
  end
  if delta <= 0 then
    vim.notify(label .. ': already at worktree file', vim.log.levels.INFO)
    return nil
  end

  local real_file = vim.uv.fs_realpath(name) or name
  local dir = vim.fn.fnamemodify(real_file, ':h')
  local base = vim.fn.fnamemodify(real_file, ':t')

  local top = vim.system({ 'git', 'rev-parse', '--show-toplevel' }, { cwd = dir, text = true }):wait()
  if top.code ~= 0 then
    vim.notify(label .. ': current file is not inside a git repository', vim.log.levels.WARN)
    return nil
  end
  local repo_root = vim.trim(top.stdout or '')

  local dirty = is_work_file_dirty(name)
  local target_idx = dirty and delta or (delta + 1)

  local commits, err = fetch_file_commits(dir, base, math.max(200, target_idx + 10))
  if not commits then
    vim.notify(label .. ': git log failed: ' .. (err or ''), vim.log.levels.ERROR)
    return nil
  end
  if #commits == 0 then
    vim.notify(label .. ': no git history for current file', vim.log.levels.WARN)
    return nil
  end

  local target = commits[target_idx]
  if not target then
    vim.notify(('%s: only %d commit(s) in file history; cannot go back %d version(s)'):format(label, #commits, delta), vim.log.levels.WARN)
    return nil
  end

  return {
    kind = 'commit',
    commit = target,
    idx = target_idx,
    total = #commits,
    state = { work_file = name, repo_root = repo_root },
  }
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
  local cmd = mode == 'diff' and 'Gvdiffsplit ' or 'Gedit '
  vim.cmd(cmd .. vim.fn.fnameescape(rev))

  if vim.api.nvim_buf_get_name(0):match '^fugitive://' then
    vim.b.git_prev_state = res.state
    M.attach_blob_keymaps(0)
  end

  local verb = mode == 'diff' and 'diffing against' or 'opened'
  vim.notify(('%s: %s %s [%d/%d] (%s)'):format(label, verb, res.commit.hash:sub(1, 7), res.idx, res.total, res.commit.subject), vim.log.levels.INFO)
end

---@param opts table
function M.diff_prev(opts)
  local n = parse_count('GdiffPrev', opts)
  if not n then
    return
  end
  open_step('diff', 'GdiffPrev', n)
end

---@param opts table
function M.edit_prev(opts)
  local n = parse_count('GeditPrev', opts)
  if not n then
    return
  end
  open_step('edit', 'GeditPrev', n)
end

---@param delta integer
function M.step(delta)
  open_step('edit', 'GeditPrev', delta)
end

return M
