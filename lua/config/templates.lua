local group = vim.api.nvim_create_augroup('UserLoadTemplates', { clear = true })
local template_dir = vim.fn.expand '~/.config/nvim/templates'

local function load_template(template_name)
  local template_path = vim.fs.joinpath(template_dir, template_name)
  vim.fn.setline(1, vim.fn.readfile(template_path))
end

vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '*.py',
  -- $ 表示跳转到最后一行
  command = '0read ~/.config/nvim/templates/skeleton.py | $',
})

vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '*.sh',
  -- $ 表示跳转到最后一行
  command = '0read ~/.config/nvim/templates/skeleton.sh | $',
})

-- C/C++ files
vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '*.c',
  command = '0read ~/.config/nvim/templates/skeleton.c | $',
})

vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '*.h',
  command = '0read ~/.config/nvim/templates/skeleton.h | 10',
})

-- Makefile
vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = 'Makefile',
  command = '0read ~/.config/nvim/templates/skeleton.Makefile | $',
})

-- CMake
vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = 'CMakeLists.txt',
  command = '0read ~/.config/nvim/templates/skeleton.CMakeLists.txt | $',
})

-- LaTeX
vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '*.tex',
  command = '0read ~/.config/nvim/templates/skeleton.tex',
})

vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '.latexmkrc',
  command = '0read ~/.config/nvim/templates/skeleton.latexmkrc | 11',
})

vim.api.nvim_create_autocmd('BufNewFile', {
  group = group,
  pattern = '.JuliaFormatter.toml',
  callback = function()
    load_template 'skeleton.JuliaFormatter.toml'
  end,
})

-- blog.jyxu.tech 笔记: 填入 front matter
-- BufReadPost: oil/yazi 新建文件时先在磁盘上创建空文件, 打开时不触发 BufNewFile
vim.api.nvim_create_autocmd({ 'BufNewFile', 'BufReadPost' }, {
  group = group,
  pattern = '*/blog.jyxu.tech/content/article/{zh,en}/*.typ',
  callback = function(ev)
    require('junyi.blog_lang').template(ev.buf)
  end,
})
