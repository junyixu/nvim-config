-- AnkiConnect note editor entry points. Only stubs live here; the implementation
-- in lua/junyi/anki.lua is required on first use.

if vim.g.loaded_junyi_anki then
  return
end
vim.g.loaded_junyi_anki = true

vim.api.nvim_create_user_command('AnkiRead', function(opts)
  require('junyi.anki').read(opts.fargs, { bang = opts.bang })
end, {
  nargs = '*',
  bang = true,
  desc = 'Read an Anki note field into a buffer that writes back on :w (default: Back)',
})
