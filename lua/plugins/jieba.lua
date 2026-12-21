-- 基于 jieba 分词，让 w/b/e/ge、iw/aw 等按中文词语移动和选择
return {
  'kkew3/jieba.vim',
  enabled = vim.g.full,
  branch = 'release',
  build = ':call jieba_vim#install()',
  -- 让 dw/cw 等操作支持 `.` 重复
  dependencies = { 'tpope/vim-repeat' },
  init = function()
    vim.g.jieba_vim_lazy = 1 -- 遇到中文才加载词典
    vim.g.jieba_vim_keymap = 1 -- 启用默认映射
  end,
}
