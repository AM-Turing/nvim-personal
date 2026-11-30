-- Personal overrides in lua/custom/, kept across updates (the directory is
-- gitignored, and bootstrap.sh/update.sh carry it over when they replace the
-- config). `./bootstrap.sh --customize` writes these files; they can also be
-- edited by hand:
--
--   lua/custom/options.lua      runs before plugins load (leader key, options)
--   lua/custom/colorscheme.lua  runs after plugins load
--   lua/custom/keymaps.lua      returns a list of hotkeys, applied after the
--                               defaults and again whenever a plugin loads, so
--                               they win over the defaults
--
-- keymaps.lua format: a list of { mode, lhs, rhs, opts }. mode and opts are as
-- for vim.keymap.set; rhs = false removes the default mapping (for example to
-- get a built-in key such as <C-d> back).
--
--   return {
--     { 'n', '<leader>w', '<cmd>write<CR>', { desc = 'Save' } },
--     { 'n', '<C-d>', false },
--   }

local M = {}

local function custom_path(name)
  return vim.fn.stdpath 'config' .. '/lua/custom/' .. name .. '.lua'
end

local function report(msg)
  -- Notify once the UI is up, so the message is not lost during startup.
  vim.schedule(function()
    vim.notify('nvim-personal: ' .. msg, vim.log.levels.ERROR)
  end)
end

--- Run lua/custom/NAME.lua if it exists. Errors are reported, not raised, so a
--- broken override never stops Neovim from starting.
---@param name string
---@return any value the file returned, or nil
function M.run(name)
  local path = custom_path(name)
  if not vim.uv.fs_stat(path) then
    return nil
  end
  local ok, result = pcall(dofile, path)
  if not ok then
    report(('error in lua/custom/%s.lua: %s'):format(name, result))
    return nil
  end
  return result
end

--- Read and check lua/custom/keymaps.lua.
---@return table|nil maps, string|nil error
function M.read_keymaps()
  local path = custom_path 'keymaps'
  if not vim.uv.fs_stat(path) then
    return {}, nil
  end
  local ok, maps = pcall(dofile, path)
  if not ok then
    return nil, tostring(maps)
  end
  if maps == nil then
    return {}, nil
  end
  if type(maps) ~= 'table' then
    return nil, 'it must return a list of { mode, lhs, rhs, opts }'
  end
  for i, m in ipairs(maps) do
    if type(m) ~= 'table' or (type(m[1]) ~= 'string' and type(m[1]) ~= 'table') or type(m[2]) ~= 'string' then
      return nil, ('entry %d is not { mode, lhs, rhs, opts }'):format(i)
    end
    if m[3] ~= false and type(m[3]) ~= 'string' and type(m[3]) ~= 'function' then
      return nil, ('entry %d (%s): rhs must be a string, a function or false'):format(i, m[2])
    end
  end
  return maps, nil
end

local keymaps = nil

local function apply(bufnr)
  for _, m in ipairs(keymaps or {}) do
    local opts = vim.tbl_extend('force', {}, m[4] or {})
    if bufnr then
      opts.buffer = bufnr
    end
    if m[3] == false then
      for _, mode in ipairs(type(m[1]) == 'table' and m[1] or { m[1] }) do
        pcall(vim.keymap.del, mode, m[2], bufnr and { buffer = bufnr } or nil)
      end
    else
      local ok, err = pcall(vim.keymap.set, m[1], m[2], m[3], opts)
      if not ok then
        report(('lua/custom/keymaps.lua: %s: %s'):format(m[2], err))
      end
    end
  end
end

--- Apply the custom hotkeys to BUFNR, on top of buffer-local defaults that a
--- plugin set for it (gitsigns calls this from its on_attach).
---@param bufnr integer
function M.apply_buffer_keymaps(bufnr)
  if keymaps and #keymaps > 0 then
    apply(bufnr)
  end
end

--- Load lua/custom/keymaps.lua and keep it on top of the defaults: plugins that
--- load later (on an event, a key or a filetype) set their own maps then.
function M.setup_keymaps()
  local maps, err = M.read_keymaps()
  if err then
    report('lua/custom/keymaps.lua not applied: ' .. err)
    return
  end
  keymaps = maps
  if #keymaps == 0 then
    return
  end
  apply(nil)
  vim.api.nvim_create_autocmd('User', {
    pattern = 'LazyLoad',
    group = vim.api.nvim_create_augroup('nvim-personal-custom-keymaps', { clear = true }),
    callback = function()
      apply(nil)
    end,
  })
end

return M
