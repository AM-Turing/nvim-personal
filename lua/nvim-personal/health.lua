-- Health checks for this Neovim configuration.
-- Run with :checkhealth nvim-personal (or :ConfigHealth).

local M = {}

local health = vim.health

--- Run a command without ever throwing. Returns nil when it cannot be started.
---@return { code: integer, stdout: string, stderr: string }|nil
local function run(cmd)
  local ok, result = pcall(function()
    return vim.system(cmd, { text = true, timeout = 5000 }):wait()
  end)
  if not ok or result == nil then
    return nil
  end
  return { code = result.code, stdout = result.stdout or '', stderr = result.stderr or '' }
end

local function has(exe)
  return vim.fn.executable(exe) == 1
end

--- Parse the first "X.Y[.Z]" in text into a version table, or nil.
local function parse_version(text)
  local major, minor, patch = (text or ''):match '(%d+)%.(%d+)%.?(%d*)'
  if not major then
    return nil
  end
  return { tonumber(major), tonumber(minor), tonumber(patch) or 0 }
end

local function version_ge(v, want)
  for i = 1, 3 do
    local a, b = v[i] or 0, want[i] or 0
    if a ~= b then
      return a > b
    end
  end
  return true
end

local function fmt(v)
  return table.concat(v, '.')
end

--- Version of a tool via `cmd`, parsing stdout first (stderr may hold harmless loader noise), then stderr.
local function probe_version(cmd)
  local res = run(cmd)
  if not res then
    return nil
  end
  return parse_version(res.stdout) or parse_version(res.stderr)
end

--- Check that an executable exists and (optionally) meets a minimum version.
---@param opts { exe: string, cmd?: string[], min?: integer[], level: 'error'|'warn', affects?: string }
local function check_tool(opts)
  local report = opts.level == 'error' and health.error or health.warn
  local suffix = opts.affects and (' (' .. opts.affects .. ')') or ''

  if not has(opts.exe) then
    report(('`%s` not found%s'):format(opts.exe, suffix))
    return false
  end
  if not opts.min then
    health.ok(('`%s` found'):format(opts.exe))
    return true
  end
  local v = probe_version(opts.cmd or { opts.exe, '--version' })
  if not v then
    health.warn(('`%s` found but its version could not be determined (need >= %s)%s'):format(opts.exe, fmt(opts.min), suffix))
    return false
  end
  if version_ge(v, opts.min) then
    health.ok(('`%s` %s'):format(opts.exe, fmt(v)))
    return true
  end
  report(('`%s` %s is too old, need >= %s%s'):format(opts.exe, fmt(v), fmt(opts.min), suffix))
  return false
end

local function check_neovim()
  health.start 'Neovim'
  local v = vim.version()
  if vim.version.ge(v, { 0, 12, 0 }) then
    health.ok('Neovim ' .. tostring(v))
  else
    health.error(('Neovim %s is too old, need >= 0.12 (treesitter `main` branch, LSP setup)'):format(tostring(v)))
  end
end

local function check_core()
  health.start 'Core executables'
  for _, exe in ipairs { 'git', 'curl', 'tar', 'unzip' } do
    check_tool { exe = exe, level = 'error' }
  end

  if has 'cc' or has 'gcc' then
    health.ok('C compiler found: ' .. (has 'cc' and 'cc' or 'gcc'))
  else
    health.error 'No C compiler (`cc` or `gcc`) found (needed to build treesitter parsers)'
  end

  check_tool { exe = 'tree-sitter', min = { 0, 26, 1 }, level = 'error', affects = 'treesitter parser installs' }
end

local function check_search()
  health.start 'Search tools'
  check_tool { exe = 'rg', level = 'warn', affects = 'Telescope live_grep' }
  if has 'fd' then
    health.ok '`fd` found'
  elseif has 'fdfind' then
    health.ok '`fdfind` found'
  else
    health.warn '`fd` (or `fdfind`) not found (faster file search)'
  end
end

local function java_major()
  -- `java -version` prints to stderr, e.g. openjdk version "21.0.2" or "1.8.0_392".
  local res = run { 'java', '-version' }
  if not res then
    return nil
  end
  local text = res.stderr .. res.stdout
  local major = tonumber(text:match 'version "(%d+)')
  if major == 1 then
    major = tonumber(text:match 'version "1%.(%d+)')
  end
  return major
end

local function check_runtimes()
  health.start 'Language runtimes (needed by Mason)'

  local node_affects = 'many LSP servers, formatters and linters'
  check_tool { exe = 'node', min = { 20, 0, 0 }, level = 'warn', affects = node_affects }
  check_tool { exe = 'npm', level = 'warn', affects = node_affects }
  check_tool { exe = 'go', cmd = { 'go', 'version' }, min = { 1, 21, 0 }, level = 'warn', affects = 'gopls, delve, golangci-lint' }

  if check_tool { exe = 'python3', level = 'warn', affects = 'Python tools and the provider venv' } then
    local res = run { 'python3', '-c', 'import venv, ensurepip' }
    if res and res.code == 0 then
      health.ok 'python3 `venv` module available'
    else
      health.warn 'python3 `venv` module missing (Debian/Ubuntu: apt install python3-venv); Mason cannot install Python tools'
    end
  end

  if not has 'java' then
    health.warn '`java` not found (jdtls needs Java 25)'
  else
    local major = java_major()
    if not major then
      health.warn '`java` found but its version could not be determined (jdtls needs Java 25)'
    elseif major >= 25 then
      health.ok('java ' .. major)
    else
      health.warn(('java %d found: jdtls needs Java 25 and will not start'):format(major))
    end
  end

  -- Mason's pypi installer uses python3, or python3.11 ... python3.14 when
  -- python3 is too old; current djlint needs 3.11.
  local best
  for _, exe in ipairs { 'python3', 'python3.14', 'python3.13', 'python3.12', 'python3.11' } do
    local res = has(exe) and run { exe, '-c', 'import sys; print("%d.%d.%d" % sys.version_info[:3])' }
    local v = res and res.code == 0 and vim.version.parse(vim.trim(res.stdout)) or nil
    if v and (not best or vim.version.gt(v, best.version)) then
      best = { exe = exe, version = v }
    end
  end
  if best and vim.version.ge(best.version, { 3, 11, 0 }) then
    health.ok(('Python for Mason tools: %s %s'):format(best.exe, tostring(best.version)))
  else
    health.warn('No Python >= 3.11 found (python3 or python3.11+); djlint stays on an older release', { 'Rerun bootstrap.sh, which installs one' })
  end

  check_tool { exe = 'ruby', min = { 3, 1, 0 }, level = 'warn', affects = 'solargraph (older release used below Ruby 3.1)' }
  check_tool { exe = 'gem', level = 'warn', affects = 'solargraph' }
  check_tool { exe = 'luarocks', level = 'warn', affects = 'luacheck' }
end

local function check_python_provider()
  health.start 'Python provider'
  local python = vim.g.python3_host_prog
  if python == nil or python == '' then
    health.warn '`vim.g.python3_host_prog` is not set'
    return
  end
  python = vim.fn.expand(python)
  if vim.fn.executable(python) ~= 1 then
    health.warn('Configured Python provider is not executable: ' .. python)
    return
  end
  health.ok('Python provider: ' .. python)

  for _, mod in ipairs { 'pynvim', 'debugpy' } do
    local res = run { python, '-c', 'import ' .. mod }
    if res and res.code == 0 then
      health.ok(('`%s` importable'):format(mod))
    else
      health.warn(('`%s` cannot be imported by %s'):format(mod, python))
    end
  end
end

local function check_vivify()
  health.start 'Vivify (Markdown preview)'
  for _, exe in ipairs { 'viv', 'vivify-server' } do
    if has(exe) then
      health.ok(('`%s` found: %s'):format(exe, vim.fn.exepath(exe)))
    else
      health.warn(('`%s` not found on PATH; Markdown preview (<leader>mp) will not work'):format(exe))
    end
  end
end

local function check_clipboard()
  health.start 'Clipboard'
  for _, exe in ipairs { 'xclip', 'xsel', 'wl-copy' } do
    if has(exe) then
      health.ok(('Clipboard tool: `%s`'):format(exe))
      return
    end
  end
  health.info 'No clipboard tool (xclip, xsel, wl-copy) found; fine on headless servers'
end

local function check_mason_packages()
  health.start 'Mason packages'
  local ok, tools = pcall(require, 'nvim-personal.tools')
  if not ok or type(tools) ~= 'table' or type(tools.mason_packages) ~= 'table' then
    health.info 'Module `nvim-personal.tools` not available; skipping'
    return
  end
  local rok, registry = pcall(require, 'mason-registry')
  if not rok then
    health.info '`mason-registry` not available (mason.nvim not installed yet); skipping'
    return
  end

  local missing = {}
  for _, name in ipairs(tools.mason_packages) do
    local iok, installed = pcall(registry.is_installed, name)
    if not iok or not installed then
      table.insert(missing, name)
    end
  end
  if #missing == 0 then
    health.ok(('All %d Mason packages installed'):format(#tools.mason_packages))
  else
    health.warn(('%d Mason package(s) not installed: %s'):format(#missing, table.concat(missing, ', ')), { 'Run :Mason to install them' })
  end
end

local function check_treesitter()
  health.start 'Treesitter parsers'
  local ok, parsers = pcall(require, 'nvim-personal.parsers')
  if not ok or type(parsers) ~= 'table' then
    health.info 'Module `nvim-personal.parsers` not available; skipping'
    return
  end
  local tok, ts = pcall(require, 'nvim-treesitter')
  if not tok or type(ts) ~= 'table' or type(ts.get_installed) ~= 'function' then
    health.info '`nvim-treesitter` (main branch) not available; skipping'
    return
  end
  local gok, installed = pcall(ts.get_installed)
  if not gok or type(installed) ~= 'table' then
    health.warn 'Could not query installed treesitter parsers'
    return
  end

  local have = {}
  for _, name in ipairs(installed) do
    have[name] = true
  end
  local missing = {}
  for _, name in ipairs(parsers) do
    if not have[name] then
      table.insert(missing, name)
    end
  end
  if #missing == 0 then
    health.ok(('All %d configured parsers installed'):format(#parsers))
  else
    health.warn(('%d parser(s) not installed: %s'):format(#missing, table.concat(missing, ', ')), { 'Run :TSInstall <name>' })
  end
end

local function check_custom()
  health.start 'Personal overrides (lua/custom/, kept across updates)'
  local dir = vim.fn.stdpath 'config' .. '/lua/custom/'
  local any = false
  for _, name in ipairs { 'options', 'colorscheme', 'keymaps' } do
    if vim.uv.fs_stat(dir .. name .. '.lua') then
      any = true
      health.info(('lua/custom/%s.lua is in use'):format(name))
    end
  end
  local leader = vim.g.mapleader == ' ' and 'Space' or vim.g.mapleader
  health.info(('Leader key: %s; colorscheme: %s'):format(tostring(leader), tostring(vim.g.colors_name)))
  local maps, err = require('nvim-personal.custom').read_keymaps()
  if err then
    health.error('lua/custom/keymaps.lua is not applied: ' .. err, { 'Fix the file, or run ./update.sh --customize' })
  elseif #maps > 0 then
    health.ok(('%d personal hotkey(s) from lua/custom/keymaps.lua'):format(#maps))
  end
  if not any then
    health.ok 'None: the defaults are in use (./bootstrap.sh --customize to change them)'
  end
end

function M.check()
  check_custom()
  check_neovim()
  check_core()
  check_search()
  check_runtimes()
  check_python_provider()
  check_vivify()
  check_clipboard()
  check_mason_packages()
  check_treesitter()
end

return M
