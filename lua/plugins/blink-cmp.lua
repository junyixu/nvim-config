-- saghen/blink.cmp – main completion engine

return {
  'saghen/blink.cmp',
  dependencies = vim.g.full and { 'archie-judd/blink-cmp-words' } or {},
  lazy = true,
  event = 'VimEnter',
  version = '1.*',
  keys = {
    {
      '<leader>t<Space>',
      function()
        local enabled = vim.g.blink_auto_show == false
        vim.g.blink_auto_show = enabled
        if not enabled then
          pcall(function()
            require('blink.cmp').hide()
          end)
        end
        vim.notify('Blink auto-show ' .. (enabled and 'enabled' or 'disabled'), vim.log.levels.INFO)
      end,
      desc = '[T]oggle Blink auto-show',
    },
  },
  --- @module 'blink.cmp'
  --- @type blink.cmp.Config
  opts = {
    -- typr (Monkeytype-like 打字练习) 里不需要补全, 且补全窗口会抢焦点打断打字
    enabled = function()
      return vim.bo.buftype ~= 'prompt' and vim.b.completion ~= false and vim.bo.filetype ~= 'typr'
    end,
    keymap = {
      -- NOTE: Keep Blink's default preset but let the plain Neovim mappings in
      -- lua/config/keymaps.lua own <Tab>/<S-Tab>, so snippet expansion/jumps
      -- still work even when the completion menu is visible.
      preset = 'default',
      ['<Tab>'] = false,
      ['<S-Tab>'] = false,
      ['<C-f>'] = false,
      ['<C-b>'] = false,
      ['<C-e>'] = false,
      ['<C-u>'] = { 'scroll_signature_up', 'fallback' },
      ['<C-d>'] = { 'scroll_signature_down', 'fallback' },

      -- <C-y>: 补全菜单开着就接受候选, 否则回落内置 i_CTRL-Y
      -- (插入上一行同列字符).
      ['<C-y>'] = { 'select_and_accept', 'fallback' },

      -- default in all keymap presets
      ['<C-k>'] = { 'show_signature', 'hide_signature', 'fallback' },
      ['<A-1>'] = {
        function(cmp)
          cmp.accept { index = 1 }
        end,
      },
      ['<A-2>'] = {
        function(cmp)
          cmp.accept { index = 2 }
        end,
      },
      ['<A-3>'] = {
        function(cmp)
          cmp.accept { index = 3 }
        end,
      },
      ['<A-4>'] = {
        function(cmp)
          cmp.accept { index = 4 }
        end,
      },
      ['<A-5>'] = {
        function(cmp)
          cmp.accept { index = 5 }
        end,
      },
      ['<A-6>'] = {
        function(cmp)
          cmp.accept { index = 6 }
        end,
      },
      ['<A-7>'] = {
        function(cmp)
          cmp.accept { index = 7 }
        end,
      },
      ['<A-8>'] = {
        function(cmp)
          cmp.accept { index = 8 }
        end,
      },
      ['<A-9>'] = {
        function(cmp)
          cmp.accept { index = 9 }
        end,
      },
      ['<A-0>'] = {
        function(cmp)
          cmp.accept { index = 10 }
        end,
      },
    },
    completion = {
      -- 禁用补全函数的自动括号
      accept = {
        auto_brackets = {
          enabled = false,
        },
      },
      documentation = { auto_show = true, auto_show_delay_ms = 2000 },
      -- ghost_text = {
      --   enabled = true,
      --   show_with_menu = false, -- only show when menu is closed
      -- },

      -- want to set the following options
      menu = {
        auto_show = function()
          return vim.g.blink_auto_show ~= false
        end,
        draw = {
          treesitter = { 'lsp' },
          columns = { { 'item_idx' }, { 'kind_icon' }, { 'label', 'label_description', gap = 1 } },
          components = {
            item_idx = {
              text = function(ctx)
                return ctx.idx == 10 and '0' or ctx.idx >= 10 and ' ' or tostring(ctx.idx)
              end,
              -- highlight = 'BlinkCmpItemIdx', -- optional, only if you want to change its color
            },
          },
        },
      },
    },
    sources = {
      default = { 'lsp', 'path', 'cmdline', 'lazydev', 'snippets' },
      providers = {
        lazydev = { module = 'lazydev.integrations.blink', score_offset = 100 },
        -- inkycap #wikilink("笔记名", label: "标签") 补全, 见 lua/junyi/blink_wikilink.lua
        wikilink = { name = 'wikilink', module = 'junyi.blink_wikilink', score_offset = 100 },
        -- markdown 里 Claude Code 风格的 @路径 补全, 见 lua/junyi/blink_at_path.lua
        at_path = { name = 'at_path', module = 'junyi.blink_at_path', score_offset = 100 },
        thesaurus = vim.g.full and {
          name = 'blink-cmp-words',
          module = 'blink-cmp-words.thesaurus',
          -- All available options
          opts = {
            -- A score offset applied to returned items.
            -- By default the highest score is 0 (item 1 has a score of -1, item 2 of -2 etc..).
            score_offset = 0,

            -- Default pointers define the lexical relations listed under each definition,
            -- see Pointer Symbols below.
            -- Default is as below ("antonyms", "similar to" and "also see").
            definition_pointers = { '!', '&', '^' },

            -- The pointers that are considered similar words when using the thesaurus,
            -- see Pointer Symbols below.
            -- Default is as below ("similar to", "also see" }
            similarity_pointers = { '&', '^' },

            -- The depth of similar words to recurse when collecting synonyms. 1 is similar words,
            -- 2 is similar words of similar words, etc. Increasing this may slow results.
            similarity_depth = 2,
          },
        } or nil,
      },
      per_filetype = {
        codecompanion = { 'codecompanion' },
        markdown = vim.g.full and { 'at_path', 'lsp', 'thesaurus' } or { 'at_path', 'lsp' },
        typst = vim.g.full and { 'wikilink', 'lsp', 'thesaurus' } or { 'wikilink', 'lsp' },
        tex = vim.g.full and { 'lsp', 'thesaurus' } or { 'lsp' },
      },
    },
    snippets = { preset = 'luasnip' },
    fuzzy = { implementation = 'prefer_rust_with_warning' },
    signature = { enabled = true },
    cmdline = {
      completion = {
        ghost_text = { enabled = true },
      },
      sources = function()
        local type = vim.fn.getcmdtype()
        if type == '/' or type == '?' then
          return { 'buffer' }
        end
        if type == ':' or type == '@' then
          -- 未闭合的 '{' 会触发 Neovim getcompletion() 报 Vim:E220: Missing }.
          local line = vim.fn.getcmdline()
          local _, opens = line:gsub('{', '')
          local _, closes = line:gsub('}', '')
          if opens > closes then
            return {}
          end
          return { 'cmdline' }
        end
        return {}
      end,
    },
  },
}
