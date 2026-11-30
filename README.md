# Neovim Personal Config

My Neovim configuration, based on a cleaned-up fork of kickstart.nvim, plus a
bootstrap script that sets up a Debian or Ubuntu machine from scratch and keeps
it updated.

Keymaps are listed in [HOTKEYS.md](HOTKEYS.md).

## Supported systems

- Debian 12 or 13, Ubuntu 22.04, 24.04 or 26.10, on x86_64 (covered by the container
  test matrix in `tests/container-test.sh` and CI).
- arm64 is implemented but untested. Vivify is skipped there because it ships
  x86_64 binaries only.
- Run as a normal user with sudo, or as root. Without sudo and not root, the
  script stops with instructions.
- Neovim 0.12 is the minimum. The bootstrap installs a pinned release.

## Quick start

```bash
git clone https://github.com/AM-Turing/nvim-personal.git ~/src/nvim-personal
cd ~/src/nvim-personal
./bootstrap.sh
```

The config that gets installed is the local checkout, including uncommitted
changes. Cloning straight into `~/.config/nvim` and running `./bootstrap.sh`
from there also works; the copy step is then skipped.

Add `--yes` for a non-interactive run that takes defaults.

If `~/.config/nvim` already exists:

- If it matches the checkout, it is left alone.
- Otherwise the script asks what to do, or you can choose up front with
  `--existing-mode`:
  - `backup-replace` moves the old config to `~/.config/nvim.backup.<timestamp>`
    and installs a fresh copy. This is the default with `--yes`.
  - `upgrade-in-place` backs up the old config, then rsyncs the checkout over it
    (`--delete`, excluding `.git`).
  - `skip` does not touch `~/.config/nvim`.

The headless steps (plugins restored from `lazy-lock.json`, Mason packages,
treesitter parsers, smoke test, health reports) block until they finish. The
script exits non-zero if any step failed.

## What gets installed

| What | Where | How |
|---|---|---|
| Runtimes and build tools (git, curl, ripgrep, fd, Python venv, Ruby, luarocks, a JDK, clipboard helpers) | system | apt. The package lists are at the top of `bootstrap.sh`. |
| Neovim | `~/tools/neovim`, linked to `~/.local/bin/nvim` | pinned release tarball, sha256 checked |
| Node.js, Go, tree-sitter CLI | under `~/tools`, linked into `~/.local/bin` | pinned, sha256 checked |
| Vivify (`viv`, `vivify-server`) | `~/tools/vivify`, linked into `~/.local/bin` | pinned, sha256 checked |
| JetBrainsMono Nerd Font | `~/.local/share/fonts/JetBrainsMonoNerdFont` | pinned, sha256 checked |
| Python provider (pynvim, debugpy) | `~/.local/share/nvim/python/venv` | pip |
| LSP servers, formatters, linters, debug adapters | Mason | package list in `lua/nvim-personal/tools.lua` |
| Treesitter parsers | nvim-treesitter | list in `lua/nvim-personal/parsers.lua` |

Pinned versions and checksums are the `readonly *_VERSION` and `*_SHA256_*`
lines at the top of `bootstrap.sh`. Look there rather than here, so this file
does not go stale.

apt installs runtimes only. Every language server, formatter, linter and debug
adapter comes from Mason. The script does not run global `npm`, `gem`, `cargo`
or `go install` commands, and there is no yarn and no Rust toolchain.

`~/.bashrc` and `~/.zshrc` (the latter only if it exists or zsh is your login
shell) get a managed block that puts `~/.local/bin` on `PATH`. Anything between
the `# >>> nvim-personal bootstrap >>>` markers is overwritten on each run.

## Options

Output of `./bootstrap.sh --help`:

```text
bootstrap.sh - install or update AM-Turing/nvim-personal

Usage:
  ./bootstrap.sh [options]
  ./bootstrap.sh --update [options]     (same as ./update.sh)

General:
  -y, --yes                Non-interactive: accept defaults, never prompt.
  --update                 Update mode: git pull ~/.config/nvim, refresh the
                           pinned tools, update plugins (rewrites lazy-lock.json),
                           Mason packages and treesitter parsers.
  --restore-lock           With --update: restore plugins to lazy-lock.json
                           instead of updating them.
  --repo-mode ssh|https    Clone method when not run from a checkout.
  --existing-mode backup-replace|upgrade-in-place|skip
                           What to do when ~/.config/nvim already exists and
                           differs from this checkout (default with --yes:
                           backup-replace).

Skip steps:
  --skip-apt               apt packages
  --skip-neovim-install    Neovim release tarball
  --skip-runtimes          Node.js, Go and tree-sitter CLI downloads
  --skip-vivify-install    Vivify binaries
  --skip-nerd-font-install JetBrainsMono Nerd Font
  --skip-python            Neovim Python provider venv
  --skip-repo              git pull of ~/.config/nvim (--update only)
  --skip-lazy              plugin restore/update
  --skip-mason             Mason package install/update
  --skip-treesitter        treesitter parser install/update
  --skip-validation        smoke test and health report
  -h, --help               Show this help.

Accepted for compatibility and ignored (these tools now come from Mason):
  --skip-node-globals --skip-rust --skip-go --skip-gem
  --skip-node --skip-markdown-preview
```

## Updating

```bash
cd ~/src/nvim-personal        # or: cd ~/.config/nvim
./update.sh
```

`./update.sh` is `./bootstrap.sh --update`. It:

- runs `git pull` in `~/.config/nvim` (skipped if that is not a git checkout),
  and re-runs the new script if the pull changed it;
- refreshes the pinned Neovim, Node.js, Go, tree-sitter and Vivify;
- runs a Lazy sync, which rewrites `lazy-lock.json`;
- updates Mason packages and treesitter parsers, then runs the smoke test.

After an update, review and commit the lockfile:

```bash
git -C ~/.config/nvim diff lazy-lock.json
git -C ~/.config/nvim commit lazy-lock.json -m "Update plugin lockfile"
```

If a plugin update broke something, `./update.sh --restore-lock` restores
plugins to the versions in `lazy-lock.json` instead of updating them.

## Verifying and troubleshooting

In Neovim:

- `:checkhealth nvim-personal` (alias `:ConfigHealth`) reports on the config,
  tools and parsers.
- `:Lazy` shows plugin state, `:Mason` shows tool state, and
  `:checkhealth vim.lsp` shows LSP status.
- `:TSLog` shows treesitter install errors.

Logs from the headless steps are in
`~/.local/state/nvim-personal/logs/<mode>-<timestamp>/` (under
`$XDG_STATE_HOME` if that is set). Each step has its own file: `plugins.log`,
`tools.log`, `parsers.log`, `smoke.log`.

Known issues:

- **Java:** jdtls needs Java 25. Debian 12 packages only Java 17, so jdtls will
  not start there until you install a newer JDK (e.g. from adoptium.net). The
  script warns about this.
- **Icons look like boxes:** the terminal is not using the Nerd Font. See
  [Terminal font](#terminal-font).
- **Vivify does not open:** check that `viv` and `vivify-server` are in
  `~/.local/bin`. If you used `--skip-vivify-install`, rerun `./bootstrap.sh`
  without it.

It is safe to rerun `./bootstrap.sh`. CI runs it twice in each container to
check that a second run is clean.

## Terminal font

Plugins such as nvim-web-devicons, neo-tree, lualine and the dashboard use
Nerd Font glyphs. The bootstrap installs JetBrainsMono Nerd Font, but the
terminal has to be told to use it.

Check the font is installed:

```bash
fc-list | grep -i "JetBrains.*Nerd"
```

GNOME Terminal:

```text
GNOME Terminal → Preferences → your active profile → Text
Enable Custom font
Select JetBrainsMono Nerd Font or JetBrainsMono Nerd Font Mono
Close and reopen the terminal
```

If you connect over SSH, or use a terminal from the host OS, select the font in
the terminal application on that machine. The terminal client does the
rendering.

To skip the font install, pass `--skip-nerd-font-install`.

## Repository layout

```text
.github/workflows/ci.yml        CI: shellcheck, stylua, container bootstrap
.luacheckrc                     luacheck settings for the Lua files
.stylua.toml                    stylua settings
HOTKEYS.md                      keymap reference
README.md                       this file
bootstrap.sh                    install and update (update.sh runs it with --update)
init.lua                        entry point
lazy-lock.json                  plugin versions
lua/nvim-personal/bootstrap.lua headless steps: plugins, tools, parsers, smoke test
lua/nvim-personal/health.lua    :checkhealth nvim-personal
lua/nvim-personal/parsers.lua   treesitter parser list
lua/nvim-personal/tools.lua     Mason package list
lua/plugins/*.lua               one file per plugin group
lua/vim-options.lua             options, global keymaps, :ConfigHealth
tests/container-test.sh         bootstrap a fresh distro container (needs Docker)
update.sh                       wrapper for ./bootstrap.sh --update
```

## Plugins

| File | Plugin and purpose |
|---|---|
| `autopairs.lua` | nvim-autopairs: automatic bracket and quote pairs |
| `completions.lua` | nvim-cmp with LuaSnip, friendly-snippets, and LSP, buffer and path sources |
| `dashboard.lua` | alpha-nvim start screen |
| `debug.lua` | nvim-dap, nvim-dap-ui, nvim-dap-go; debugpy for Python through Mason |
| `formatting.lua` | conform.nvim |
| `gitsigns.lua` | Git signs, hunk actions, blame and diffs |
| `indent_line.lua` | indent guides (indent-blankline) |
| `linting.lua` | nvim-lint |
| `lsp-config.lua` | nvim-lspconfig, mason.nvim, mason-tool-installer |
| `lualine.lua` | statusline |
| `neotree.lua` | Neo-tree file explorer |
| `nightfox.lua` | colorscheme |
| `telescope.lua` | fuzzy finder, with the ui-select extension |
| `treesitter.lua` | nvim-treesitter (main branch) and textobjects |
| `vivify.lua` | Vivify Markdown preview (`:Vivify`, `<leader>mp`) |

## Keymaps

See [HOTKEYS.md](HOTKEYS.md). Leader is Space.

## Testing

```bash
shellcheck bootstrap.sh update.sh tests/container-test.sh
stylua --check .
```

The container test runs `./bootstrap.sh --yes` twice in a fresh Docker container:

```bash
tests/container-test.sh debian:13 user repo
```

The arguments are `IMAGE [root|user] [repo|config]`. `repo` copies a checkout to
`~/src/nvim-personal`. `config` clones into `~/.config/nvim`. The test copies
the working tree as it is, so uncommitted changes are tested. The CI matrix
(`.github/workflows/ci.yml`) covers debian:12, debian:13, ubuntu:22.04,
ubuntu:24.04 and ubuntu:26.10.

Environment variables read by `tests/container-test.sh`:

- `DOCKER_NETWORK`: `docker --network` value (default `host`).
- `KEEP_LOGS_DIR`: copy the bootstrap logs here after the run.
