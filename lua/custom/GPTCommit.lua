-- GPTCommit.lua（KISS）
--
-- 功能：根据 `git diff` 调用 AI API（默认 DeepSeek）生成 commit message。
--       若当前目录（向上至仓库根目录）存在 `CLAUDE.md` / `AGENTS.md`（优先 `CLAUDE.md`），会将其作为仓库规范注入 prompt。
-- 依赖：git、curl、api_client、vim-fugitive（用于解析仓库路径，缺失时退回 git rev-parse）。
--
-- 命令：`:GptCommit [path]`
--   - `path` 为空：复用 vim-fugitive 从当前 buffer 解析所属仓库（兼容 worktree、submodule、`COMMIT_EDITMSG`、`fugitive://`、oil 等）；无文件时退回 cwd。
--   - `path` 非空：解析指定路径所属仓库。
--   - 生成后：插入到当前 buffer（光标行上方）。
--
-- 配置：
--   - `vim.g.gpt_commit_key`（默认按模型读取环境变量：`DEEPSEEK_API_KEY` / `GEMINI_API_KEY` / `GITCOMMIT_API_KEY` / `OPENAI_API_KEY`）
--   - `vim.g.gpt_commit_model`（默认 `deepseek-flash`）
--   - `vim.g.gpt_commit_url`（默认随模型自动选择，DeepSeek 使用 `https://api.deepseek.com/chat/completions`）
--   - `vim.g.gpt_commit_staged`（默认 1：优先 staged；为空会 fallback 到 unstaged）
--   - `vim.g.gpt_commit_max_lines`（默认 160：限制喂给模型的 diff 行数）

local api_client = require 'custom.api_client'

local M = {}

local function normalize_path(path)
  if not path or path == '' then
    return ''
  end
  local p = vim.uv.fs_realpath(path) or vim.fs.normalize(path)
  if #p > 1 then
    p = p:gsub('/+$', '')
  end
  return p
end

local function is_same_or_subpath(path, parent)
  if path == '' or parent == '' then
    return false
  end
  if path == parent then
    return true
  end
  local prefix = parent == '/' and '/' or (parent .. '/')
  return vim.startswith(path, prefix)
end

local function existing_dir(path)
  local cur = path
  while cur and cur ~= '' do
    if vim.fn.isdirectory(cur) == 1 then
      return cur
    end
    local parent = vim.fs.dirname(cur)
    if not parent or parent == cur then
      break
    end
    cur = parent
  end
  return ''
end

local function read_file(path)
  local fd = io.open(path, 'r')
  if not fd then
    return nil
  end
  local content = fd:read '*a'
  fd:close()
  content = content and vim.trim(content) or ''
  return content ~= '' and content or nil
end

-- 查找并读取当前目录（向上至仓库根目录）内的 CLAUDE.md / AGENTS.md（优先 CLAUDE.md）
local function read_repo_instructions(start_path, root)
  local groups = {
    { 'CLAUDE.md', 'claude.md' },
    { 'AGENTS.md', 'agents.md' },
  }
  local dirs = {}
  local seen = {}
  local function add_dir(dir)
    if dir and dir ~= '' and not seen[dir] then
      seen[dir] = true
      table.insert(dirs, dir)
    end
  end

  local cur = normalize_path(existing_dir(start_path))
  local stop = normalize_path(root)

  if is_same_or_subpath(cur, stop) then
    while true do
      add_dir(cur)
      if cur == stop then
        break
      end
      local parent = vim.fs.dirname(cur)
      if not parent or parent == cur then
        break
      end
      cur = parent
    end
  else
    add_dir(stop)
  end

  for _, candidates in ipairs(groups) do
    for _, dir in ipairs(dirs) do
      for _, name in ipairs(candidates) do
        local path = vim.fs.joinpath(dir, name)
        local content = read_file(path)
        if content then
          return content, name
        end
      end
    end
  end

  return nil, nil
end

local function build_prompt(instructions, source_name)
  local base = [[Generate a git commit message for my changes.

Default format (use unless overridden by repository instructions below):
<type>(scope): <brief summary>

- Explain technical improvement or benefit
- Note any interface or behavior changes

Default requirements:
- Header: conventional commit format, under 80 chars
- Body: 2-3 bullet points starting with action verbs
- Focus on WHAT changed and WHY, not HOW
- Be specific
- <type> is one of feat, fix, docs, style, refactor, perf, test, chore
- Use meaningful scope if applicable, e.g.: feat(fugitive.vim)
- Use present tense, imperative mood

Always:
- Output only the commit message, no labels, markdown fences, or formatting markers]]

  if instructions and instructions ~= '' then
    return base
      .. '\n\nRepository instructions (from '
      .. (source_name or 'CLAUDE.md')
      .. '; if they specify a commit message format or rules, those OVERRIDE the default format and requirements above):\n\n'
      .. instructions
  end

  return base
end

local function ensure_fugitive()
  if vim.fn.exists '*FugitiveGitDir' == 1 and vim.fn.exists '*FugitiveWorkTree' == 1 then
    return true
  end
  pcall(function()
    require('lazy').load { plugins = { 'vim-fugitive' } }
  end)
  return vim.fn.exists '*FugitiveGitDir' == 1 and vim.fn.exists '*FugitiveWorkTree' == 1
end

local function pick_start_dir(candidate_path, root, git_dir, allow_cwd_fallback)
  local norm_root = normalize_path(root)
  local norm_git = normalize_path(git_dir)

  local function valid_worktree_dir(path)
    local dir = normalize_path(existing_dir(path))
    if dir == '' then
      return nil
    end
    if is_same_or_subpath(dir, norm_root) and not is_same_or_subpath(dir, norm_git) then
      return dir
    end
    return nil
  end

  local dir = valid_worktree_dir(candidate_path)
  if dir then
    return dir
  end

  if allow_cwd_fallback then
    dir = valid_worktree_dir(vim.uv.cwd() or vim.fn.getcwd())
    if dir then
      return dir
    end
  end

  return norm_root ~= '' and norm_root or root
end

-- 解析仓库根目录（worktree root）、规则查找起始目录与 git_dir。
-- 优先复用 vim-fugitive 的 FugitiveGitDir / FugitiveExtractGitDir / FugitiveWorkTree / FugitiveReal，
-- 兼容普通仓库、git worktree、submodule、.git/COMMIT_EDITMSG、fugitive://、oil 等场景。
function M.resolve_repo(repo_path)
  local target = type(repo_path) == 'string' and vim.trim(repo_path) or ''
  local explicit = target ~= ''

  if not explicit and vim.bo.filetype == 'oil' then
    local ok, oil = pcall(require, 'oil')
    local oil_dir = ok and oil.get_current_dir and oil.get_current_dir() or ''
    if oil_dir ~= '' then
      target = oil_dir
    end
  end

  if ensure_fugitive() then
    local git_dir = target ~= '' and vim.fn.FugitiveExtractGitDir(target) or vim.fn.FugitiveGitDir()
    if git_dir == '' then
      local bufname = vim.api.nvim_buf_get_name(0)
      local label = target ~= '' and target or (bufname ~= '' and bufname or (vim.uv.cwd() or vim.fn.getcwd()))
      return nil, nil, nil, ('Not a git repository: %s'):format(label)
    end

    local root = vim.fn.FugitiveWorkTree(git_dir)
    if root == '' then
      return nil, nil, nil, ('Not a git work tree (bare repository): %s'):format(git_dir)
    end

    local real = target ~= '' and vim.fn.FugitiveReal(target) or vim.fn.FugitiveReal()
    local start_dir = pick_start_dir(real, root, git_dir, not explicit)
    return root, start_dir, git_dir, nil
  end

  -- Fallback：无 vim-fugitive 时退回 git rev-parse
  local fallback_path = target ~= '' and target or vim.api.nvim_buf_get_name(0)
  local start = existing_dir(fallback_path ~= '' and vim.fn.fnamemodify(fallback_path, ':p') or (vim.uv.cwd() or vim.fn.getcwd()))
  local root_res = start ~= '' and vim.system({ 'git', '-C', start, 'rev-parse', '--show-toplevel' }, { text = true }):wait() or { code = 1 }
  local root = root_res.code == 0 and vim.trim(root_res.stdout or '') or ''
  if root == '' then
    return nil, nil, nil, ('Not a git repository: %s'):format(fallback_path ~= '' and fallback_path or start)
  end
  local start_dir = pick_start_dir(start, root, '', not explicit)
  return root, start_dir, '', nil
end

local function run_git_diff(root, git_dir, staged)
  local cmd = { 'git', '-C', root }
  if git_dir and git_dir ~= '' then
    table.insert(cmd, '--git-dir=' .. git_dir)
    table.insert(cmd, '--work-tree=' .. root)
  end
  table.insert(cmd, 'diff')
  if staged then
    table.insert(cmd, '--staged')
  end
  return vim.system(cmd, { text = true }):wait()
end

local function resolve_api_key(model)
  if vim.g.gpt_commit_key and vim.g.gpt_commit_key ~= '' then
    return vim.g.gpt_commit_key
  end

  local url = vim.g.gpt_commit_url or ''
  if url:match 'deepseek' or (url == '' and model:match '^deepseek') then
    return os.getenv 'DEEPSEEK_API_KEY' or ''
  end
  if url:match 'gemini' or url:match 'generativelanguage' or (url == '' and model:match '^gemini%-') then
    return os.getenv 'GEMINI_API_KEY' or os.getenv 'GITCOMMIT_API_KEY' or ''
  end

  return os.getenv 'GITCOMMIT_API_KEY' or os.getenv 'OPENAI_API_KEY' or os.getenv 'DEEPSEEK_API_KEY' or ''
end

function M.generate(repo_path)
  local model = vim.g.gpt_commit_model or 'deepseek-flash'
  local key = resolve_api_key(model)
  if key == '' then
    return nil, ('Missing API key for model `%s`: set vim.g.gpt_commit_key or matching env var (e.g. DEEPSEEK_API_KEY)'):format(model)
  end

  local max_lines = tonumber(vim.g.gpt_commit_max_lines) or 160
  local staged = (vim.g.gpt_commit_staged == nil) or (vim.g.gpt_commit_staged == 1)

  local root, start_dir, git_dir, repo_err = M.resolve_repo(repo_path)
  if not root then
    return nil, repo_err
  end

  local diff_res = run_git_diff(root, git_dir, staged)
  if diff_res.code ~= 0 then
    return nil, 'Failed to run `git diff`'
  end
  local diff = diff_res.stdout or ''

  if diff == '' and staged then
    local unstaged_res = run_git_diff(root, git_dir, false)
    if unstaged_res.code ~= 0 then
      return nil, 'Failed to run `git diff`'
    end
    diff = unstaged_res.stdout or ''
  end
  if diff == '' then
    return nil, 'No changes'
  end

  local lines = vim.split(diff, '\n', { plain = true })
  if #lines > max_lines then
    diff = table.concat(lines, '\n', 1, max_lines)
  end

  local instructions, source_name = read_repo_instructions(start_dir, root)

  local messages = {
    { role = 'system', content = build_prompt(instructions, source_name) },
    { role = 'user', content = diff },
  }

  return api_client.smart_request(key, model, messages)
end

function M.cmd(path)
  vim.notify('Generating commit message...', vim.log.levels.INFO, { title = 'GPTCommit' })

  local msg, err = M.generate(path)
  if not msg then
    vim.notify(err or 'Failed to generate commit message.', vim.log.levels.ERROR, { title = 'GPTCommit' })
    return
  end

  local row = vim.api.nvim_win_get_cursor(0)[1]
  vim.api.nvim_buf_set_lines(0, row - 1, row - 1, false, vim.split(msg, '\n', { plain = true, trimempty = true }))
  vim.cmd 'redraw'
  vim.notify('Commit message generated.', vim.log.levels.INFO, { title = 'GPTCommit' })
end

return M
