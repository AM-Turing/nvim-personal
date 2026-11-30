-- nvim-treesitter `main` branch.
--
-- `main` is a rewrite: it only installs parsers and queries. Highlighting,
-- indentation and textobjects are enabled per buffer below. It requires
-- Neovim 0.12+, a C compiler and the `tree-sitter` CLI (>= 0.26.1); bootstrap.sh
-- installs all of them.
--
-- Parsers listed in lua/nvim-personal/parsers.lua are installed on startup if
-- missing. Other languages are installed on first use when nvim-treesitter
-- knows them. Both are skipped while bootstrap.sh drives Neovim headlessly
-- (NVIM_PERSONAL_BOOTSTRAP=1), because the script installs parsers itself and
-- waits for them.

local function textobject_keymaps(buf)
  local select = require 'nvim-treesitter-textobjects.select'
  local move = require 'nvim-treesitter-textobjects.move'

  local function map(modes, lhs, fn, desc)
    vim.keymap.set(modes, lhs, fn, { buffer = buf, desc = desc })
  end

  for lhs, query in pairs {
    af = '@function.outer',
    ['if'] = '@function.inner',
    ac = '@class.outer',
    ic = '@class.inner',
    aa = '@parameter.outer',
    ia = '@parameter.inner',
  } do
    map({ 'x', 'o' }, lhs, function()
      select.select_textobject(query, 'textobjects')
    end, 'Select ' .. query)
  end

  -- Class motions use ]] / [[ (upstream's suggestion) so that ]c / [c stay
  -- with gitsigns' next/previous hunk.
  local moves = {
    { ']f', 'goto_next_start', '@function.outer', 'Next function start' },
    { ']F', 'goto_next_end', '@function.outer', 'Next function end' },
    { '[f', 'goto_previous_start', '@function.outer', 'Previous function start' },
    { '[F', 'goto_previous_end', '@function.outer', 'Previous function end' },
    { ']]', 'goto_next_start', '@class.outer', 'Next class start' },
    { '][', 'goto_next_end', '@class.outer', 'Next class end' },
    { '[[', 'goto_previous_start', '@class.outer', 'Previous class start' },
    { '[]', 'goto_previous_end', '@class.outer', 'Previous class end' },
  }
  for _, m in ipairs(moves) do
    map({ 'n', 'x', 'o' }, m[1], function()
      move[m[2]](m[3], 'textobjects')
    end, m[4])
  end
end

-- Start treesitter features in a buffer. Returns false if no parser is available.
local function attach(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return false
  end
  if not pcall(vim.treesitter.start, buf) then
    return false
  end
  -- Experimental upstream, but this config had treesitter indent enabled before.
  vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
  -- Deferred so these buffer-local maps win over ftplugin maps (python.vim,
  -- rust.vim, ... map ]] and [[), whose FileType handler runs after this one.
  vim.schedule(function()
    if vim.api.nvim_buf_is_valid(buf) then
      textobject_keymaps(buf)
    end
  end)
  return true
end

return {
  {
    'nvim-treesitter/nvim-treesitter',
    branch = 'main',
    lazy = false, -- upstream does not support lazy-loading
    build = ':TSUpdate',
    config = function()
      local ts = require 'nvim-treesitter'
      local bootstrapping = vim.env.NVIM_PERSONAL_BOOTSTRAP == '1'

      if not bootstrapping and vim.fn.executable 'tree-sitter' == 1 then
        local installed = ts.get_installed()
        local missing = vim.tbl_filter(function(lang)
          return not vim.list_contains(installed, lang)
        end, require 'nvim-personal.parsers')
        if #missing > 0 then
          ts.install(missing)
        end
      end

      local available -- computed lazily; get_available() reads the parser table
      vim.api.nvim_create_autocmd('FileType', {
        group = vim.api.nvim_create_augroup('nvim_personal_treesitter', { clear = true }),
        callback = function(args)
          if attach(args.buf) or bootstrapping or vim.fn.executable 'tree-sitter' == 0 then
            return
          end
          -- No parser yet: install it on first use if nvim-treesitter knows the language.
          local lang = vim.treesitter.language.get_lang(args.match)
          available = available or ts.get_available()
          if lang and vim.list_contains(available, lang) then
            ts.install(lang):await(function()
              vim.schedule(function()
                attach(args.buf)
              end)
            end)
          end
        end,
      })
    end,
  },

  {
    'nvim-treesitter/nvim-treesitter-textobjects',
    branch = 'main',
    lazy = false,
    dependencies = { 'nvim-treesitter/nvim-treesitter' },
    config = function()
      require('nvim-treesitter-textobjects').setup {
        select = { lookahead = true },
        move = { set_jumps = true },
      }
    end,
  },
}
