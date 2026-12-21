-- 基于 jieba 分词，让 w/b/e/ge、iw/aw 等按中文词语移动和选择；W/B/E/gE、iW/aW 保持 Vim 原生行为
return {
  'kkew3/jieba.vim',
  enabled = vim.g.full,
  branch = 'release',
  build = ':call jieba_vim#install()',
  -- 让 dw/cw 等操作支持 `.` 重复
  dependencies = { 'tpope/vim-repeat' },
  init = function()
    vim.g.jieba_vim_lazy = 1 -- 遇到中文才加载词典
    -- 自定义词典，每行 `词语 词频 [词性]`；不支持注释，格式出错会导致插件加载失败
    vim.g.jieba_vim_user_dict = vim.fn.stdpath 'config' .. '/dict/jieba.txt'
  end,
  config = function()
    -- 只绑小写。jieba 的 WORD 同样按分词停顿（只是不单独停在标点上），所以 W/B/E/gE、iW/aW 不绑，保持 Vim 原生行为
    for _, key in ipairs { 'w', 'b', 'e', 'ge' } do
      vim.keymap.set({ 'n', 'x', 'o' }, key, '<Plug>(Jieba_' .. key .. ')')
    end
    for _, key in ipairs { 'iw', 'aw' } do
      vim.keymap.set({ 'x', 'o' }, key, '<Plug>(Jieba_' .. key .. ')')
    end
    vim.keymap.set('i', '<C-w>', '<Plug>(Jieba_C_w)')
  end,
}
