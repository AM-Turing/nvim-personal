-- Single source of truth for everything Mason should install.
--
-- Names are Mason *registry package* names (https://github.com/mason-org/mason-registry,
-- packages/<name>/package.yaml), NOT lspconfig or conform/nvim-lint names.
-- Consumed by mason-tool-installer (lua/plugins/lsp-config.lua) and by the bootstrap
-- script: `require('nvim-personal.tools').mason_packages`.
--
-- If you add a formatter to lua/plugins/formatting.lua, a linter to lua/plugins/linting.lua
-- or a server to lua/plugins/lsp-config.lua, add its Mason package here too.
return {
  mason_packages = {
    -- Language servers (one per entry of `servers` in lua/plugins/lsp-config.lua)
    'ansible-language-server', -- ansiblels
    'bash-language-server', -- bashls
    'clangd', -- clangd
    'css-lsp', -- cssls
    'dockerfile-language-server', -- dockerls
    'gopls', -- gopls
    'html-lsp', -- html
    'intelephense', -- intelephense
    'jdtls', -- jdtls
    'json-lsp', -- jsonls
    'lua-language-server', -- lua_ls
    'markdown-oxide', -- markdown_oxide
    'pyright', -- pyright
    'rust-analyzer', -- rust_analyzer
    'solargraph', -- solargraph
    'terraform-ls', -- terraformls
    'typescript-language-server', -- ts_ls
    'yaml-language-server', -- yamlls
    'zls', -- zls

    -- Formatters (lua/plugins/formatting.lua)
    'beautysh', -- zsh
    'black', -- python
    'clang-format', -- c, cpp
    'djlint', -- html
    'gofumpt', -- go
    'isort', -- python
    'markdownlint', -- markdown (also a linter)
    'prettier', -- web, json, yaml, graphql
    'shfmt', -- sh
    'stylua', -- lua

    -- Linters (lua/plugins/linting.lua)
    'codespell', -- text
    'cpplint', -- c, cpp
    'eslint_d', -- javascript, typescript, svelte
    'golangci-lint', -- go
    'hadolint', -- dockerfile
    'jsonlint', -- json
    'luacheck', -- lua
    'pylint', -- python
    'shellcheck', -- sh
    'yamllint', -- yaml

    -- Debug adapters (lua/plugins/debug.lua)
    'debugpy', -- python
    'delve', -- go
  },
}
