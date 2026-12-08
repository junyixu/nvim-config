-- GPTCommit.lua（KISS）
--
-- 功能：根据 `git diff` 调用 AI API（默认 DeepSeek）生成 commit message。
--       若当前目录（向上至仓库根目录）存在 `CLAUDE.md` / `AGENTS.md`（优先 `CLAUDE.md`），会将其作为仓库规范注入 prompt。
-- 依赖：git、curl、api_client。
--
-- 命令：`:GptCommit [path]`
--   - `path` 为空：使用当前 buffer 所在目录；若无文件则用 cwd。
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

  local cur = vim.uv.fs_realpath(start_path) or vim.fs.normalize(start_path)
  local stop = vim.uv.fs_realpath(root) or vim.fs.normalize(root)

  if cur == stop or vim.startswith(cur, stop .. '/') then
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
    add_dir(start_path)
    add_dir(root)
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

-- 获取 git 仓库根目录（兼容 worktree 和普通仓库）
local function get_repo_root(start_path)
  local root_res = vim.system({ 'git', '-C', start_path, 'rev-parse', '--show-toplevel' }, { text = true }):wait()
  return root_res.code == 0 and vim.trim(root_res.stdout or '') or ''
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

  local root = get_repo_root(repo_path)
  if root == '' then
    return nil, ('Not a git repository: %s'):format(repo_path)
  end

  local diff_cmd = { 'git', '-C', root, 'diff' }
  if staged then
    table.insert(diff_cmd, '--staged')
  end
  local diff_res = vim.system(diff_cmd, { text = true }):wait()
  if diff_res.code ~= 0 then
    return nil, 'Failed to run `git diff`'
  end
  local diff = diff_res.stdout or ''

  if diff == '' and staged then
    diff = (vim.system({ 'git', '-C', root, 'diff' }, { text = true }):wait().stdout or '')
  end
  if diff == '' then
    return nil, 'No changes'
  end

  local lines = vim.split(diff, '\n', { plain = true })
  if #lines > max_lines then
    diff = table.concat(lines, '\n', 1, max_lines)
  end

  local instructions, source_name = read_repo_instructions(repo_path, root)

  local messages = {
    { role = 'system', content = build_prompt(instructions, source_name) },
    { role = 'user', content = diff },
  }

  return api_client.smart_request(key, model, messages)
end

function M.cmd(_)
  -- 直接使用当前工作目录，兼容 worktree 和普通仓库
  local cwd = vim.uv.cwd() or vim.fn.getcwd()

  vim.notify('Generating commit message...', vim.log.levels.INFO, { title = 'GPTCommit' })

  local msg, err = M.generate(cwd)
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
