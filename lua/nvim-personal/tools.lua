-- Single source of truth for everything Mason should install.
--
-- Names are Mason *registry package* names (https://github.com/mason-org/mason-registry,
-- packages/<name>/package.yaml), NOT lspconfig or conform/nvim-lint names.
-- Consumed by mason-tool-installer (lua/plugins/lsp-config.lua) and by the bootstrap
-- script: `require('nvim-personal.tools').mason_packages`.
--
-- If you add a formatter to lua/plugins/formatting.lua, a linter to lua/plugins/linting.lua
-- or a server to lua/plugins/lsp-config.lua, add its Mason package here too.
local M = {}

M.mason_packages = {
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
}

-- Packages whose latest release needs a newer runtime than an older supported
-- distro ships (Ubuntu 22.04 has Ruby 3.0 and Python 3.10). On such a machine
-- the bootstrap installs the last release that still supports the local
-- runtime instead of failing; everywhere else it installs the latest.
local runtime_pins = {
  solargraph = {
    runtime = { 'ruby', '-e', 'print RUBY_VERSION' },
    below = '3.1', -- solargraph >= 0.59 requires Ruby >= 3.1
    version = '0.58.3',
  },
  djlint = {
    runtime = { 'python3', '-c', 'import sys; print("%d.%d.%d" % sys.version_info[:3])' },
    below = '3.11', -- djlint >= 1.46.5 requires Python >= 3.11
    version = '1.46.4',
  },
}

--- Version to install for a Mason package, or nil for the registry's latest.
--- Runs the package's runtime once to read its version, so call it only when installing.
---@param name string Mason package name
---@return string|nil
function M.pinned_version(name)
  local pin = runtime_pins[name]
  if not pin or vim.fn.executable(pin.runtime[1]) == 0 then
    return nil
  end
  local res = vim.system(pin.runtime, { text = true }):wait()
  local v = res.code == 0 and vim.version.parse(vim.trim(res.stdout or '')) or nil
  if v and vim.version.lt(v, pin.below) then
    return pin.version
  end
  return nil
end

return M
