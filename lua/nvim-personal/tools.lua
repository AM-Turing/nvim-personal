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
-- distro ships (Ubuntu 22.04 has Ruby 3.0 and Python 3.10). bootstrap.sh
-- installs a newer Ruby and Python there; if that failed and was rolled back,
-- the bootstrap installs the last release that still supports the runtime
-- Mason will use, instead of failing.
--
-- `runtimes` lists the executables Mason may use, best first: Mason's gem
-- installer runs `gem` (so `ruby` on PATH decides), and its pypi installer
-- falls back to python3.11 ... python3.14 when python3 is too old.
local py_version = { '-c', 'import sys; print("%d.%d.%d" % sys.version_info[:3])' }
local runtime_pins = {
  solargraph = {
    runtimes = { { 'ruby', '-e', 'print RUBY_VERSION' } },
    below = '3.1', -- solargraph >= 0.59 requires Ruby >= 3.1
    version = '0.58.3',
  },
  djlint = {
    runtimes = vim.tbl_map(function(exe)
      return { exe, unpack(py_version) }
    end, { 'python3', 'python3.14', 'python3.13', 'python3.12', 'python3.11' }),
    below = '3.11', -- djlint >= 1.46.5 requires Python >= 3.11
    version = '1.46.4',
  },
}

--- Highest version among the package's runtimes, or nil if none runs.
local function best_runtime_version(pin)
  local best
  for _, cmd in ipairs(pin.runtimes) do
    if vim.fn.executable(cmd[1]) == 1 then
      local res = vim.system(cmd, { text = true }):wait()
      local v = res.code == 0 and vim.version.parse(vim.trim(res.stdout or '')) or nil
      if v and (not best or vim.version.gt(v, best)) then
        best = v
      end
    end
  end
  return best
end

--- Version to install for a Mason package, or nil for the registry's latest.
--- Runs the package's runtimes to read their versions, so call it only when installing.
---@param name string Mason package name
---@return string|nil
function M.pinned_version(name)
  local pin = runtime_pins[name]
  if not pin then
    return nil
  end
  local v = best_runtime_version(pin)
  if v and vim.version.lt(v, pin.below) then
    return pin.version
  end
  return nil
end

--- The fallback version pinned_version() may return for a package, or nil.
--- An installed copy at this version is replaced once the runtime is new enough.
---@param name string Mason package name
---@return string|nil
function M.fallback_version(name)
  return runtime_pins[name] and runtime_pins[name].version or nil
end

return M
