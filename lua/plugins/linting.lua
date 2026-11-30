return {
  'mfussenegger/nvim-lint',
  event = {
    'BufReadPre',
    'BufNewFile',
  },
  config = function()
    local lint = require 'lint'

    lint.linters_by_ft = {
      -- Web / frontend
      javascript = { 'eslint_d' },
      typescript = { 'eslint_d' },
      javascriptreact = { 'eslint_d' },
      typescriptreact = { 'eslint_d' },
      svelte = { 'eslint_d' },

      -- Python
      python = { 'pylint' },

      -- Shell (bash scripts use the `sh` filetype; shellcheck does not support zsh)
      sh = { 'shellcheck' },

      -- C / C++
      c = { 'cpplint' },
      cpp = { 'cpplint' },

      -- Go
      go = { 'golangcilint' },

      -- Docker
      dockerfile = { 'hadolint' },

      -- Data / config
      json = { 'jsonlint' },
      yaml = { 'yamllint' },

      -- Docs / prose
      markdown = { 'markdownlint' },
      text = { 'codespell' },

      -- Lua
      lua = { 'luacheck' },
    }

    local lint_augroup = vim.api.nvim_create_augroup('nvim_lint', { clear = true })

    -- nvim-lint reports a missing executable as an error on every event, so the
    -- automatic runs only use linters whose command is actually installed.
    local function is_available(linter)
      local cmd = linter.cmd
      if type(cmd) == 'function' then
        cmd = cmd()
      end
      return type(cmd) == 'string' and vim.fn.executable(cmd) == 1
    end

    vim.api.nvim_create_autocmd({ 'BufEnter', 'BufWritePost', 'InsertLeave' }, {
      group = lint_augroup,
      callback = function()
        if vim.bo.modifiable then
          lint.try_lint(nil, { filter = is_available })
        end
      end,
    })

    vim.keymap.set('n', '<leader>l', function()
      lint.try_lint()
    end, { desc = 'Trigger linting for current file' })
  end,
}
