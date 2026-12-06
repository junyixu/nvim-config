-- Edit Anki note fields directly in Neovim via AnkiConnect (Legacy API v6).
-- Required lazily by plugin/anki.lua on first :AnkiRead.
--
-- Deliberately stays on Legacy API v6 (`POST /`) instead of the newer JSON-RPC
-- API (`/api/v1`): v1 rejects writes with `editorConflict` while the target note
-- is open in Anki's Browser/editor, whereas Legacy v6 suits lightweight scripts
-- and interactive flows like `:AnkiRead` that want open editors to flush and
-- reload in place on write.
--
-- Options (read on every call):
--   vim.g.anki_connect_url   default 'http://127.0.0.1:8765'
--   vim.g.anki_connect_key   optional AnkiConnect apiKey
--   vim.g.anki_default_field default 'Back'

local M = {}

local DEFAULT_URL = 'http://127.0.0.1:8765'

local function anki_url()
  return vim.g.anki_connect_url or DEFAULT_URL
end

local function build_payload(action, params)
  local body = {
    action = action,
    version = 6,
  }
  if params ~= nil then
    body.params = params
  end
  if vim.g.anki_connect_key and vim.g.anki_connect_key ~= '' then
    body.key = vim.g.anki_connect_key
  end
  return vim.json.encode(body)
end

local function curl_cmd()
  return {
    'curl',
    '-sS',
    '--connect-timeout',
    '3',
    '--max-time',
    '10',
    '-X',
    'POST',
    anki_url(),
    '-H',
    'Content-Type: application/json',
    '--data-binary',
    '@-',
  }
end

local function parse_response(res)
  if res.code ~= 0 then
    if res.code == 7 then
      return nil, ('Cannot connect to AnkiConnect (%s); ensure Anki is running'):format(anki_url())
    end
    local detail = vim.trim(res.stderr or '')
    return nil, ('curl failed (exit %d)%s'):format(res.code, detail ~= '' and ': ' .. detail or '')
  end

  local ok, decoded = pcall(vim.json.decode, res.stdout or '')
  if not ok or type(decoded) ~= 'table' then
    return nil, 'AnkiConnect returned invalid JSON: ' .. vim.trim(res.stdout or ''):sub(1, 200)
  end

  if decoded.error ~= nil and decoded.error ~= vim.NIL then
    return nil, tostring(decoded.error)
  end

  return decoded.result, nil
end

-- Legacy API v6 flushes and reloads open Browser editors on write, so Browser can stay open.
-- Synchronous wait ensures `modified` is cleared before :wq / :x checks buffer state.
local function request_sync(action, params)
  local res = vim.system(curl_cmd(), { stdin = build_payload(action, params), text = true }):wait(12000)
  return parse_response(res)
end

local function request_async(action, params, cb)
  vim.system(curl_cmd(), { stdin = build_payload(action, params), text = true }, function(res)
    local result, err = parse_response(res)
    vim.schedule(function()
      cb(result, err)
    end)
  end)
end

local function ordered_field_names(fields)
  local names = vim.tbl_keys(fields)
  table.sort(names, function(a, b)
    local oa = (fields[a] and fields[a].order) or math.huge
    local ob = (fields[b] and fields[b].order) or math.huge
    if oa ~= ob then
      return oa < ob
    end
    return a < b
  end)
  return names
end

local function resolve_field_name(fields, requested)
  if fields[requested] then
    return requested
  end
  local lower = requested:lower()
  for name in pairs(fields) do
    if name:lower() == lower then
      return name
    end
  end
  return nil
end

local function find_existing_buf(nid, field)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      local meta = vim.b[buf].anki
      if type(meta) == 'table' and meta.nid == nid and meta.field == field then
        return buf
      end
    end
  end
  return nil
end

local function html_to_lines(html)
  local has_crlf = html:find('\r\n', 1, true) ~= nil
  local normalized = has_crlf and html:gsub('\r\n', '\n') or html
  return vim.split(normalized, '\n', { plain = true }), has_crlf and '\r\n' or '\n'
end

local function set_buf_html(buf, html, clear_undo)
  local lines, eol = html_to_lines(html)
  if clear_undo then
    local ul = vim.bo[buf].undolevels
    vim.bo[buf].undolevels = -1
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].undolevels = ul
  else
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  end
  vim.bo[buf].modified = false
  return eol
end

local function write_buf(buf)
  local meta = vim.b[buf].anki
  if type(meta) ~= 'table' or not meta.nid or not meta.field then
    vim.notify('Anki: buffer is missing note metadata', vim.log.levels.ERROR)
    return
  end

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local content = table.concat(lines, meta.eol or '\n')

  local _, err = request_sync('updateNoteFields', {
    note = {
      id = meta.nid,
      fields = { [meta.field] = content },
    },
  })
  if err then
    vim.notify(('Anki write failed (%d [%s]): %s'):format(meta.nid, meta.field, err), vim.log.levels.ERROR)
    return
  end

  vim.bo[buf].modified = false
  vim.notify(('Anki: updated nid:%d [%s]'):format(meta.nid, meta.field), vim.log.levels.INFO)
end

local function reload_buf(buf)
  local meta = vim.b[buf].anki
  if type(meta) ~= 'table' or not meta.nid or not meta.field then
    return
  end

  local infos, err = request_sync('notesInfo', { notes = { meta.nid } })
  if err then
    vim.notify('Anki reload failed: ' .. err, vim.log.levels.ERROR)
    return
  end

  local note = type(infos) == 'table' and infos[1] or nil
  if type(note) ~= 'table' or not note.noteId or type(note.fields) ~= 'table' or not note.fields[meta.field] then
    vim.notify(('Anki: note %d or field %s not found'):format(meta.nid, meta.field), vim.log.levels.ERROR)
    return
  end

  local eol = set_buf_html(buf, note.fields[meta.field].value or '', false)
  meta.eol = eol
  vim.b[buf].anki = meta
  vim.notify(('Anki: reloaded %d [%s]'):format(meta.nid, meta.field), vim.log.levels.INFO)
end

local function open_field_buf(note, field, opts)
  local nid = note.noteId
  local html = (note.fields[field] and note.fields[field].value) or ''
  local existing = find_existing_buf(nid, field)

  if existing then
    local wins = vim.fn.win_findbuf(existing)
    if #wins > 0 then
      vim.api.nvim_set_current_win(wins[1])
    else
      vim.cmd.tabnew()
      vim.api.nvim_win_set_buf(0, existing)
    end

    if vim.bo[existing].modified and not opts.bang then
      vim.notify('Anki: buffer has unsaved changes; switched to existing window (use :AnkiRead! to force reload)', vim.log.levels.WARN)
      return
    end

    local eol = set_buf_html(existing, html, false)
    local meta = vim.b[existing].anki
    meta.eol = eol
    vim.b[existing].anki = meta
    return
  end

  vim.cmd.tabnew()
  local buf = vim.api.nvim_get_current_buf()

  -- `acwrite` triggers only BufWriteCmd (not BufWritePre), keeping conform from auto-formatting raw HTML
  vim.bo[buf].buftype = 'acwrite'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_name(buf, ('anki://%d/%s'):format(nid, field))

  local eol = set_buf_html(buf, html, true)
  vim.b[buf].anki = {
    nid = nid,
    field = field,
    model = note.modelName,
    eol = eol,
  }
  vim.bo[buf].filetype = 'html'

  local group = vim.api.nvim_create_augroup('AnkiConnectBuf_' .. buf, { clear = true })
  vim.api.nvim_create_autocmd('BufWriteCmd', {
    group = group,
    buffer = buf,
    callback = function(args)
      write_buf(args.buf)
    end,
  })
  vim.api.nvim_create_autocmd('BufReadCmd', {
    group = group,
    buffer = buf,
    callback = function(args)
      reload_buf(args.buf)
    end,
  })
end

local function fetch_and_open(nid, requested_field, opts)
  request_async('notesInfo', { notes = { nid } }, function(infos, err)
    if err then
      vim.notify('Anki read failed: ' .. err, vim.log.levels.ERROR)
      return
    end

    local note = type(infos) == 'table' and infos[1] or nil
    if type(note) ~= 'table' or not note.noteId or type(note.fields) ~= 'table' then
      vim.notify(('Anki: note nid=%d not found'):format(nid), vim.log.levels.ERROR)
      return
    end

    local names = ordered_field_names(note.fields)
    if #names == 0 then
      vim.notify(('Anki: note %d has no editable fields'):format(nid), vim.log.levels.ERROR)
      return
    end

    if requested_field and requested_field ~= '' then
      local matched = resolve_field_name(note.fields, requested_field)
      if not matched then
        vim.notify(("Anki: field '%s' not found (available: %s)"):format(requested_field, table.concat(names, ', ')), vim.log.levels.ERROR)
        return
      end
      open_field_buf(note, matched, opts)
      return
    end

    local default_field = vim.g.anki_default_field or 'Back'
    local matched_default = resolve_field_name(note.fields, default_field)
    if matched_default then
      open_field_buf(note, matched_default, opts)
      return
    end

    -- Prompt for a field when the note type lacks the default field (e.g. Cloze or custom models)
    vim.ui.select(names, {
      prompt = ('Anki %d (%s) select field:'):format(nid, note.modelName or '?'),
    }, function(choice)
      if choice then
        open_field_buf(note, choice, opts)
      end
    end)
  end)
end

local function note_snippet(note)
  local names = ordered_field_names(note.fields or {})
  local first = names[1] and note.fields[names[1]] and note.fields[names[1]].value or ''
  local plain = first:gsub('<[^>]+>', ' '):gsub('%s+', ' ')
  plain = vim.trim(plain)
  if #plain > 60 then
    plain = plain:sub(1, 60) .. '...'
  end
  return plain
end

local function resolve_active_nid(cb)
  request_async('guiSelectedNotes', nil, function(selected, err)
    if err then
      vim.notify('Anki read failed: ' .. err, vim.log.levels.ERROR)
      return
    end

    if type(selected) == 'table' and #selected == 1 then
      cb(selected[1])
      return
    end

    if type(selected) == 'table' and #selected > 1 then
      local subset = vim.list_slice(selected, 1, 50)
      request_async('notesInfo', { notes = subset }, function(infos, info_err)
        if info_err or type(infos) ~= 'table' or #infos == 0 then
          cb(selected[1])
          return
        end
        vim.ui.select(infos, {
          prompt = ('Browser has %d notes selected; pick one to edit:'):format(#selected),
          format_item = function(item)
            return ('%d  [%s]  %s'):format(item.noteId, item.modelName or '?', note_snippet(item))
          end,
        }, function(choice)
          if choice and choice.noteId then
            cb(choice.noteId)
          end
        end)
      end)
      return
    end

    request_async('guiCurrentCard', nil, function(card, card_err)
      if card_err then
        vim.notify('Anki read failed: ' .. card_err, vim.log.levels.ERROR)
        return
      end
      if type(card) == 'table' and card.note then
        cb(card.note)
        return
      end
      vim.notify('Anki: no nid given, no Browser selection, and no active review card', vim.log.levels.WARN)
    end)
  end)
end

local function parse_args(fargs)
  if not fargs or #fargs == 0 then
    return nil, nil
  end
  if fargs[1]:match '^%d+$' then
    local nid = tonumber(fargs[1])
    local field = #fargs > 1 and table.concat(fargs, ' ', 2) or nil
    return nid, field
  end
  return nil, table.concat(fargs, ' ')
end

function M.read(fargs, opts)
  opts = opts or {}
  local nid, field = parse_args(fargs)
  if nid then
    fetch_and_open(nid, field, opts)
    return
  end
  resolve_active_nid(function(active_nid)
    fetch_and_open(active_nid, field, opts)
  end)
end

return M
