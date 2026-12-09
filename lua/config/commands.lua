vim.api.nvim_create_user_command('E', function(opts)
  local parts = vim.split(opts.args, ':', { plain = true })
  local file = parts[1] or ''
  local cmd = parts[2]

  if file:sub(1, 1) == '@' then
    file = file:sub(2)
  end
  if file == '' then
    vim.notify('E command expects {file}:{cmd}', vim.log.levels.ERROR)
    return
  end

  vim.cmd.tabedit(file)
  if cmd and cmd ~= '' then
    vim.cmd(cmd)
  end
end, { nargs = 1, complete = 'file' })

pcall(vim.api.nvim_del_user_command, 'JuliaStackOpen')
vim.api.nvim_create_user_command('JuliaStackOpen', function()
  local handled = require('util.julia_stacktrace').try_open_at_cursor()
  if not handled then
    vim.notify('No Julia file:line found on this line', vim.log.levels.WARN)
  end
end, { desc = 'Open Julia stacktrace location under cursor (from @ file:line)' })

do
  local gtags_ref = require 'custom.gtags_ref'
  gtags_ref.setup {
    quickfix_max_height = 10,
  }

  pcall(vim.api.nvim_del_user_command, 'Gtags')
  vim.api.nvim_create_user_command('Gtags', function(opts)
    gtags_ref.gtags(opts.args)
  end, { nargs = '*' })

  pcall(vim.api.nvim_del_user_command, 'Gtagsa')
  vim.api.nvim_create_user_command('Gtagsa', function(opts)
    gtags_ref.gtagsa(opts.args)
  end, { nargs = '*' })

  vim.cmd [[
    cabbrev ttr Gtags -r
    cabbrev tts Gtags -s
    cabbrev ttd Gtags -d
    cabbrev rg sil grep
  ]]
end

do
  local GPTCommit = require 'custom.GPTCommit'

  pcall(vim.api.nvim_del_user_command, 'GptCommit')
  vim.api.nvim_create_user_command('GptCommit', function(opts)
    GPTCommit.cmd(opts.args)
  end, { nargs = '?', complete = 'file' })
end

-- 自定义远程对比命令
-- eg: :DiffRemote
-- :DiffRemote 192.168.1.100
-- :vertical diffsplit oil-ssh://junyi@100.85.19.60//home/junyi/.claude/CLAUDE.md
vim.api.nvim_create_user_command('DiffRemote', function(opts)
  -- 1. 获取当前文件的绝对路径
  local local_path = vim.fn.expand '%:p'

  -- 2. 设置默认的远程信息 (你可以根据需求修改这些默认值)
  local user = 'junyi'
  local host = opts.args ~= '' and opts.args or '100.85.19.60'

  -- 3. 构造 oil-ssh 路径
  -- 注意：这里假设远程路径与本地路径完全一致
  local remote_url = string.format('oil-ssh://%s@%s/%s', user, host, local_path)

  -- 4. 执行垂直分屏对比
  vim.cmd('vertical diffsplit ' .. remote_url)
end, {
  nargs = '?', -- 接受 0 或 1 个参数（远程 IP/Host）
  desc = 'Compare current file with its remote counterpart using oil-ssh',
})

vim.api.nvim_create_user_command(
  'DiffRemotePicker',
  require('junyi.telescope_tailscale').diff,
  { desc = 'Pick a Tailscale node or ~/.ssh/config host to diff the current file against' }
)

-- 精准对比 / 打开「当前文件」的上一版（跳过其他文件的 commit，支持 --follow 追踪重命名）：
--   未提交改动 / 未保存修改：1 = 该文件最近一次 commit（HEAD 中该文件的版本）
--   工作区干净：1 = 该文件倒数第 2 次 commit；传参 [n]（或 count）可向前看第 n 版
--   在打开的 fugitive:// 历史 buffer 中可继续 :GeditPrev / ,gel 或 [v / ]v 翻版并回到工作区
vim.api.nvim_create_user_command('GdiffPrev', function(opts)
  require('junyi.git_prev').diff_prev(opts)
end, {
  nargs = '?',
  count = 0,
  desc = 'Git diff against the Nth previous version of the current file (vertical if the window is wide, else horizontal)',
})

vim.api.nvim_create_user_command('GvdiffPrev', function(opts)
  require('junyi.git_prev').vdiff_prev(opts)
end, {
  nargs = '?',
  count = 0,
  desc = 'Vertical git diff against the Nth previous version of the current file',
})

vim.api.nvim_create_user_command('GhdiffPrev', function(opts)
  require('junyi.git_prev').hdiff_prev(opts)
end, {
  nargs = '?',
  count = 0,
  desc = 'Horizontal git diff against the Nth previous version of the current file',
})

vim.api.nvim_create_user_command('GeditPrev', function(opts)
  require('junyi.git_prev').edit_prev(opts)
end, {
  nargs = '?',
  count = 0,
  desc = 'Open the Nth previous version of the current file in the current window',
})

vim.api.nvim_create_user_command('GveditPrev', function(opts)
  require('junyi.git_prev').vedit_prev(opts)
end, {
  nargs = '?',
  count = 0,
  desc = 'Open the Nth previous version of the current file in a vertical split',
})

vim.api.nvim_create_user_command('Gep', function(opts)
  require('junyi.git_prev').edit_prev(opts)
end, {
  nargs = '?',
  count = 0,
  desc = 'Alias for :GeditPrev (supports :2Gep and :Gep 2)',
})

vim.api.nvim_create_user_command('FixMath', require('util.re').fix_markdown_latex, { desc = 'Convert LaTeX delimiters to $ and $$ with strict spacing' })

vim.api.nvim_create_user_command('Make', require('junyi.make').async_make, {})
vim.api.nvim_create_user_command('LMake', require('junyi.make').async_lmake, {})

-- 用 sudo 保存没有写权限的文件: 在命令行输入 w!! 回车
-- 原 vim 写法 `ca w!! w !sudo tee "%"` 在 Neovim 里会因为没有 tty 拿不到密码,
-- 所以改成一个命令, 需要时在浮动终端里输密码 (见 custom/sudo_write.lua)
vim.api.nvim_create_user_command('SudoWrite', require('custom.sudo_write').write, {
  desc = 'Write current file with sudo (password prompt in a floating terminal)',
})
vim.cmd.cabbrev { 'w!!', 'SudoWrite' }

vim.cmd [[
command! BufOnly execute '%bdelete|edit #|normal `"'
cabbrev cc CodeCompanion
cabbrev ccc CodeCompanionChat
cabbrev make Make
cabbrev mak Make
cabbrev lmak LMake
cabbrev lmake LMake
]]
