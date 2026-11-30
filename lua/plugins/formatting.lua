return {
  'stevearc/conform.nvim',
  event = { 'BufReadPre', 'BufNewFile' },
  config = function()
    local conform = require 'conform'

    -- Every formatter named here is installed by Mason, see lua/nvim-personal/tools.lua.
    -- Filetypes without an entry (e.g. terraform, rust) fall back to the LSP formatter.
    conform.setup {
      formatters_by_ft = {
        javascript = { 'prettier' },
        typescript = { 'prettier' },
        javascriptreact = { 'prettier' },
        typescriptreact = { 'prettier' },
        svelte = { 'prettier' },
        css = { 'prettier' },
        html = { 'djlint' },
        json = { 'prettier' },
        yaml = { 'prettier' },
        markdown = { 'markdownlint' },
        graphql = { 'prettier' },
        lua = { 'stylua' },
        python = { 'isort', 'black' },
        -- Bash scripts use the `sh` filetype; shfmt does not support zsh.
        sh = { 'shfmt' },
        zsh = { 'beautysh' },
        c = { 'clang-format' },
        cpp = { 'clang-format' },
        go = { 'gofumpt' },
      },
      -- Formatters that start Node or Python (prettier, markdownlint, djlint,
      -- black) can take over a second on a cold start or a busy VM; at 500 ms
      -- the save went through unformatted with a timeout warning.
      format_on_save = {
        lsp_format = 'fallback',
        timeout_ms = 2000,
      },
    }

    vim.keymap.set({ 'n', 'v' }, '<leader>f', function()
      conform.format {
        lsp_format = 'fallback',
        async = false,
        timeout_ms = 3000,
      }
    end, { desc = 'Format file or selected range' })
  end,
}
