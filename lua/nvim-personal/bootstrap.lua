-- Headless steps driven by bootstrap.sh.
--
-- Each step blocks until its work is finished, verifies the result, prints a
-- short report to stdout and exits Neovim: status 0 on success, 1 on failure.
--
--   nvim --headless -c "lua require('nvim-personal.bootstrap').run('plugins')"
--
-- Steps: plugins, tools, parsers, smoke. Set NVIM_PERSONAL_MODE=update to move
-- plugins, Mason packages and parsers forward instead of installing the pinned
-- or missing ones. bootstrap.sh also sets NVIM_PERSONAL_BOOTSTRAP=1, which
-- stops the config from starting its own background installs.

local M = {}

local MINUTE = 60 * 1000

local function out(fmt, ...)
  io.stdout:write(string.format(fmt, ...) .. '\n')
  io.stdout:flush()
end

local function updating()
  return vim.env.NVIM_PERSONAL_MODE == 'update'
end

--- Plugins: restore to lazy-lock.json (install) or update (update), then verify.
function M.plugins()
  local lazy = require 'lazy'
  local opts = { wait = true, show = false }

  if updating() then
    out 'Updating plugins (Lazy sync); lazy-lock.json will record the new commits'
    lazy.sync(opts)
  else
    out 'Restoring plugins to lazy-lock.json'
    lazy.restore(opts)
    lazy.clean(opts)
  end

  local Config = require 'lazy.core.config'
  local Plugin = require 'lazy.core.plugin'
  local Lock = require 'lazy.manage.lock'
  local Git = require 'lazy.manage.git'

  local problems = {}
  for name, plugin in pairs(Config.plugins) do
    if not plugin._.installed then
      table.insert(problems, name .. ': not installed')
    elseif Plugin.has_errors(plugin) then
      table.insert(problems, name .. ': errors during install/update (open :Lazy for details)')
    elseif not updating() then
      local lock = Lock.get(plugin)
      local info = Git.info(plugin.dir)
      local branch = Git.get_branch(plugin)
      if lock and lock.branch and branch and lock.branch ~= branch then
        -- Restore checks out the locked commit even if it is on another branch.
        table.insert(problems, ('%s: lazy-lock.json pins branch %s but the spec uses %s; regenerate the lockfile'):format(name, lock.branch, branch))
      elseif lock and lock.commit and info and info.commit ~= lock.commit then
        table.insert(problems, ('%s: at %s, lockfile pins %s'):format(name, info.commit:sub(1, 7), lock.commit:sub(1, 7)))
      end
    end
  end

  table.sort(problems)
  for _, p in ipairs(problems) do
    out('  FAILED %s', p)
  end
  out('Plugins: %d installed, %d problem(s)', vim.tbl_count(Config.plugins), #problems)
  return #problems == 0
end

--- Mason: install every package in nvim-personal.tools (and update in update mode).
function M.tools()
  local tools = require('nvim-personal.tools').mason_packages
  local pinned_version = require('nvim-personal.tools').pinned_version
  local registry = require 'mason-registry'

  local refreshed = false
  registry.refresh(function()
    refreshed = true
  end)
  if not vim.wait(5 * MINUTE, function()
    return refreshed
  end, 200) then
    out 'Mason registry refresh timed out'
    return false
  end

  local failures = {}
  local queue = {}
  for _, name in ipairs(tools) do
    if not registry.has_package(name) then
      table.insert(failures, name .. ': not in the Mason registry')
    else
      local pkg = registry.get_package(name)
      local fallback = require('nvim-personal.tools').fallback_version(name)
      if not pkg:is_installed() then
        table.insert(queue, { pkg = pkg, opts = { version = pinned_version(name) } })
      elseif fallback and pkg:get_installed_version() == fallback and not pinned_version(name) then
        -- Installed as the old-runtime fallback, and the runtime has since been
        -- upgraded (bootstrap.sh installed a newer Ruby/Python): move to the latest.
        -- This also rebuilds gems whose native extensions belong to the old Ruby.
        out('  %s %s was the fallback for an older runtime; replacing it', name, fallback)
        table.insert(queue, { pkg = pkg, opts = { version = pkg:get_latest_version() } })
      elseif updating() then
        local current = pkg:get_installed_version()
        local wanted = pinned_version(name) or pkg:get_latest_version()
        if current ~= wanted then
          table.insert(queue, { pkg = pkg, opts = { version = wanted } })
        end
      end
    end
  end

  out('Mason: %d package(s) configured, %d to install or update', #tools, #queue)

  local active, next_index, done, total = 0, 1, 0, #queue
  local max_parallel = 4
  -- GitHub's release downloads sometimes fail for a moment (an odd HTTP
  -- status, which Mason's wget does not retry), so a failed install gets two
  -- more tries after a pause.
  local retry_delays = { 10, 30 }

  local function start_next()
    while active < max_parallel and next_index <= #queue do
      local item = queue[next_index]
      next_index = next_index + 1
      active = active + 1
      local name = item.pkg.name
      item.attempt = (item.attempt or 0) + 1
      if item.attempt == 1 then
        out('  installing %s%s', name, item.opts.version and (' ' .. item.opts.version) or '')
      else
        out('  retrying  %s (try %d)', name, item.attempt)
      end
      local ok, err = pcall(item.pkg.install, item.pkg, item.opts, function(success, result)
        vim.schedule(function()
          active = active - 1
          local delay = retry_delays[item.attempt]
          if success then
            done = done + 1
            out('  ok        %s', name)
          elseif delay then
            out('  failed    %s: %s; trying again in %ds', name, tostring(result), delay)
            vim.defer_fn(function()
              table.insert(queue, item)
              start_next()
            end, delay * 1000)
          else
            done = done + 1
            out('  FAILED    %s: %s', name, tostring(result))
            table.insert(failures, name .. ': ' .. tostring(result))
          end
          start_next()
        end)
      end)
      if not ok then
        active = active - 1
        done = done + 1
        table.insert(failures, name .. ': ' .. tostring(err))
      end
    end
  end

  start_next()
  if not vim.wait(45 * MINUTE, function()
    return done == total
  end, 500) then
    table.insert(failures, 'timed out waiting for Mason installs')
  end

  -- Verify end state rather than trusting callbacks.
  for _, name in ipairs(tools) do
    if registry.has_package(name) and not registry.is_installed(name) then
      local already = vim.iter(failures):any(function(f)
        return vim.startswith(f, name .. ':')
      end)
      if not already then
        table.insert(failures, name .. ': not installed after install step')
      end
    end
  end

  if #failures > 0 then
    out 'Mason failures (details: :MasonLog, or the mason.log file in stdpath("log")):'
    for _, f in ipairs(failures) do
      out('  - %s', f)
    end
  end
  out('Mason: %d/%d packages installed', #tools - #failures, #tools)
  return #failures == 0
end

--- Treesitter: install the parsers in nvim-personal.parsers (and update in update mode).
function M.parsers()
  local ts = require 'nvim-treesitter'
  local wanted = require 'nvim-personal.parsers'

  if vim.fn.executable 'tree-sitter' == 0 then
    out 'tree-sitter CLI not found on PATH; cannot build parsers'
    return false
  end

  if updating() then
    out 'Updating installed treesitter parsers'
    ts.update():wait(30 * MINUTE)
  end

  out('Installing treesitter parsers: %s', table.concat(wanted, ' '))
  ts.install(wanted, { summary = true }):wait(30 * MINUTE)

  local installed = ts.get_installed()
  local missing = vim.tbl_filter(function(lang)
    return not vim.list_contains(installed, lang)
  end, wanted)
  if #missing > 0 then
    out('Parsers missing after install: %s (see :TSLog)', table.concat(missing, ' '))
  end
  out('\nTreesitter: %d/%d parsers installed', #wanted - #missing, #wanted)
  return #missing == 0
end

-- Sample files for the smoke test, and the LSP server expected to attach to each.
local samples = {
  {
    file = 'README.md',
    lsp = 'markdown_oxide',
    text = { '# Smoke test', '', 'Some *text* with `code`.', '', '```lua', 'print("hi")', '```' },
  },
  {
    file = 'main.go',
    lsp = 'gopls',
    text = { 'package main', '', 'import "fmt"', '', 'func main() {', '\tfmt.Println("hi")', '}' },
  },
  { file = 'sample.lua', lsp = 'lua_ls', text = { 'local M = {}', '', 'function M.f(x)', '  return x + 1', 'end', '', 'return M' } },
  { file = 'script.sh', lsp = 'bashls', text = { '#!/usr/bin/env bash', 'set -euo pipefail', '', 'main() {', '  echo "hi"', '}', '', 'main "$@"' } },
  -- These three prove the language runtimes bootstrap.sh may have installed:
  -- jdtls needs Java 25, solargraph Ruby >= 3.1, and saving the HTML file runs
  -- djlint (Python >= 3.11). No Java/Ruby treesitter parser is configured.
  {
    file = 'Main.java',
    lsp = 'jdtls',
    treesitter = false,
    text = { 'public class Main {', '    public static void main(String[] args) {', '        System.out.println("hi");', '    }', '}' },
  },
  { file = 'sample.rb', lsp = 'solargraph', treesitter = false, text = { 'def greet(name)', '  puts "hi #{name}"', 'end', '', "greet('x')" } },
  {
    file = 'index.html',
    lsp = 'html',
    text = { '<!DOCTYPE html>', '<html>', '  <head><title>Smoke</title></head>', '  <body>', '    <p>hi</p>', '  </body>', '</html>' },
  },
}

-- Lines in :messages that indicate something went wrong.
local error_patterns = { 'E%d+:', 'Error', 'error:', 'stack traceback', 'not available', '[Ff]ailed' }

--- Smoke test: open one file per main filetype, require treesitter highlighting
--- and an attached LSP client, save it (format-on-save and lint run), and fail
--- on any warning/error notification or error-looking message.
function M.smoke()
  local problems = {}
  local function problem(fmt, ...)
    table.insert(problems, string.format(fmt, ...))
  end

  local notify = vim.notify
  vim.notify = function(msg, level, opts)
    if (level or vim.log.levels.INFO) >= vim.log.levels.WARN then
      problem('notification: %s', tostring(msg))
    end
    return notify(msg, level, opts)
  end

  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  vim.fn.writefile({ 'module smoke', '', 'go 1.22' }, dir .. '/go.mod')
  vim.cmd.cd(vim.fn.fnameescape(dir))

  for _, s in ipairs(samples) do
    local path = dir .. '/' .. s.file
    vim.fn.writefile(s.text, path)
    vim.cmd.edit(vim.fn.fnameescape(path))
    local buf = vim.api.nvim_get_current_buf()
    local ft = vim.bo[buf].filetype

    if s.treesitter ~= false and not vim.treesitter.highlighter.active[buf] then
      problem('%s: treesitter highlighting not active (filetype %s)', s.file, ft)
    end

    local attached = vim.wait(60 * 1000, function()
      return #vim.lsp.get_clients { bufnr = buf, name = s.lsp } > 0
    end, 200)
    if not attached then
      problem('%s: LSP %s did not attach within 60s', s.file, s.lsp)
    end

    vim.cmd 'silent write'
    vim.wait(2000)
    out('  %-10s filetype=%-8s treesitter=%-5s lsp=%s', s.file, ft, tostring(vim.treesitter.highlighter.active[buf] ~= nil), attached and s.lsp or 'none')
  end

  -- Let late async errors (LSP exits, linter failures) surface.
  vim.wait(3000)

  local messages = vim.api.nvim_exec2('messages', { output = true }).output
  for line in vim.gsplit(messages, '\n', { plain = true }) do
    for _, pat in ipairs(error_patterns) do
      if line:find(pat) then
        problem('message: %s', line)
        break
      end
    end
  end

  vim.notify = notify
  for _, p in ipairs(problems) do
    out('  FAILED %s', p)
  end
  out('Smoke test: %d problem(s)', #problems)
  return #problems == 0
end

--- Run a step and exit Neovim with its status.
function M.run(step)
  local fn = M[step]
  local ok, result = xpcall(function()
    assert(type(fn) == 'function', 'unknown step: ' .. tostring(step))
    return fn()
  end, debug.traceback)
  if not ok then
    out('Step %s raised an error:\n%s', step, result)
  end
  vim.cmd(ok and result and 'qall!' or 'cquit 1')
end

return M
