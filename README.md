<div align="center">

<h1>nvim-personal</h1>

<b>A complete Neovim setup that installs itself.</b><br>
<b>One script, from a fresh Debian or Ubuntu machine to a working editor.</b><br><br>

<a href="LICENSE.md"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-555555?style=flat-square"></a>
<img alt="Neovim 0.12" src="https://img.shields.io/badge/Neovim-0.12-57A143?style=flat-square">
<img alt="Debian 12 | 13" src="https://img.shields.io/badge/Debian-12%20%7C%2013-A81D33?style=flat-square">
<img alt="Ubuntu 22.04 | 24.04 | 26.10" src="https://img.shields.io/badge/Ubuntu-22.04%20%7C%2024.04%20%7C%2026.10-E95420?style=flat-square">
<img alt="x86_64 and arm64" src="https://img.shields.io/badge/arch-x86__64%20%7C%20arm64-3157c8?style=flat-square">
<img alt="Lua" src="https://img.shields.io/badge/Lua-2C2D72?style=flat-square"><br><br>

<a href="#what-it-looks-like">What it looks like</a> · <a href="#get-started">Get started</a> · <a href="#learn-more">Learn more</a> · <a href="#hotkeys">Hotkeys</a> · <a href="#about">About</a><br><br>

<code>git clone https://github.com/AM-Turing/nvim-personal.git ~/src/nvim-personal && cd ~/src/nvim-personal && ./bootstrap.sh</code><br><br>

<a href="docs/readme/editing.png"><img alt="Neovim editing a shell script, with the Neo-tree file explorer on the left and the statusline at the bottom" src="docs/readme/editing.png" width="900"></a>

</div>
<br>

My Neovim configuration: a cleaned-up fork of kickstart.nvim with language
servers, formatting, linting, debugging, Git and Markdown preview for about
twenty languages. It ships with `bootstrap.sh`, which takes a fresh Debian or
Ubuntu machine to a working editor, and `update.sh`, which keeps it current.

The bootstrap does the parts that usually go wrong by hand:

- *Neovim, Node.js, Go and the tree-sitter CLI* are pinned releases, checked
  against a sha256 before anything is replaced.
- *Every language server, formatter, linter and debug adapter* comes from
  Mason, from one list in `lua/nvim-personal/tools.lua`.
- *Old distro runtimes are handled:* where the release ships a Java, Python
  or Ruby too old for the tools (Debian 12, Ubuntu 22.04), a current one is
  installed from its official source, validated, and rolled back if it fails.
- *It finishes what it starts:* plugins, Mason packages and treesitter parsers
  are installed and checked before the script exits, then a smoke test opens
  Markdown, Go, Lua, shell, Java, Ruby and HTML files and fails the run on any
  error.
- *It sets up the rest and respects your changes:* on a GNOME desktop the
  terminal font is set too. If you later change the font, login shell, leader
  key, colorscheme or hotkeys, reruns and updates keep your choices (or ask),
  and `--customize` walks you through changing them.

---

## What it looks like

<table>
  <tr>
    <td align="center" width="33%"><a href="docs/readme/dashboard.png"><img src="docs/readme/dashboard.png" alt="Start screen with the NeoVim header, recent files for the current folder and recent files overall" width="280"></a><br><b>Start screen</b><br><sub>Recent files, here and everywhere</sub></td>
    <td align="center" width="33%"><a href="docs/readme/explorer.png"><img src="docs/readme/explorer.png" alt="Neo-tree file explorer next to the start screen, with Git-ignored files marked" width="280"></a><br><b>File explorer</b><br><sub>Neo-tree with icons and Git status</sub></td>
    <td align="center" width="33%"><a href="docs/readme/editing.png"><img src="docs/readme/editing.png" alt="Editing a shell script with treesitter highlighting and the statusline" width="280"></a><br><b>Editing</b><br><sub>Treesitter highlighting, LSP and lualine</sub></td>
  </tr>
</table>

Everything else in the box:

- **Language servers** for Ansible, Bash, C and C++, CSS, Docker, Go, HTML,
  Java, JSON, Lua, Markdown, PHP, Python, Ruby, Rust, Terraform,
  JavaScript and TypeScript, YAML and Zig, with hover, go-to-definition and
  code actions.
- **Format on save** with conform.nvim (prettier, black and isort, stylua,
  shfmt, gofumpt, clang-format, djlint and more), falling back to the language
  server.
- **Linting** with nvim-lint as you edit and save: shellcheck, golangci-lint,
  pylint, eslint_d, hadolint, luacheck, markdownlint, yamllint and others.
- **Fuzzy finding** with Telescope: files, live grep, buffers and help.
- **Completion and snippets** with nvim-cmp, LuaSnip and friendly-snippets.
- **Debugging** with nvim-dap and its UI, set up for Go (delve) and Python
  (debugpy).
- **Git** in the gutter with gitsigns: stage, reset, preview, blame and diff
  hunks.
- **Treesitter** highlighting and text objects for functions, classes and
  parameters.
- **Markdown preview** in the browser with Vivify.
- **A health check**, `:checkhealth nvim-personal`, that reports on runtimes,
  tools, Mason packages and parsers.

---

## Get started

You need Debian 12 or 13, or Ubuntu 22.04, 24.04 or 26.10, on x86_64, and a
user with `sudo` (or root). arm64 is supported by the script but not yet
tested.

1. **Get the code.**

   ```bash
   git clone https://github.com/AM-Turing/nvim-personal.git ~/src/nvim-personal
   cd ~/src/nvim-personal
   ```

2. **Run the bootstrap.**

   ```bash
   ./bootstrap.sh
   ```

   It installs the system packages, Neovim and the runtimes, copies this
   checkout (including uncommitted changes) to `~/.config/nvim`, and waits
   until plugins, Mason packages and parsers are installed and the smoke test
   has passed. The first run takes about ten minutes. Add `--yes` to accept
   every default without prompts. It is safe to run again.

3. **Check the font.** On a GNOME desktop (GNOME Terminal, or Ptyxis on
   Ubuntu 25.10 and later) the bootstrap sets the terminal font to
   **JetBrainsMono Nerd Font Mono 11** for you. Over SSH, or with another
   terminal, select it yourself so icons render; see *Terminal font* under
   [Learn more](#learn-more).

4. **Open a new shell and start Neovim.**

   ```bash
   nvim
   ```

   Run `:checkhealth nvim-personal` once to confirm everything is in place.

To update later, run `./update.sh` from the same folder. It pulls the latest
config, updates plugins, Mason packages and parsers, and runs the smoke test
again. If a plugin update breaks something, `./update.sh --restore-lock` puts
plugins back to the versions in the committed `lazy-lock.json`.

If `~/.config/nvim` already exists and differs from the checkout, the script
asks whether to back it up and replace it (the default with `--yes`), update it
in place, or leave it alone. Your personal overrides in `lua/custom/` are kept
either way. Cloning straight into `~/.config/nvim` and running `./bootstrap.sh`
there also works.

To change the terminal font, login shell, leader key, colorscheme or hotkeys,
add `--customize` to either script: after everything is installed it shows
each setting with its current value and the default, and applies what you pick.
See *Personal settings and --customize* under [Learn more](#learn-more).

---

## Learn more

<details>
<summary><b>What gets installed, and where</b></summary>

| What | Where | How |
|---|---|---|
| Runtimes and build tools (git, curl, ripgrep, fd, Python venv, Ruby, luarocks, a JDK, clipboard helpers) | system | apt. The package lists are at the top of `bootstrap.sh`. |
| Java 25, Python 3.11+, Ruby 3.1+, only where the release packages an older one (Java on Debian 12; Python and Ruby on Ubuntu 22.04) | `~/tools/{java,python,ruby}/<version>`, linked into `~/.local/bin` | Eclipse Temurin JDK; Python and Ruby built from the python.org and ruby-lang.org source releases. Pinned, sha256 checked, validated, rolled back on failure. |
| Neovim | `~/tools/neovim`, linked to `~/.local/bin/nvim` | pinned release tarball, sha256 checked |
| Node.js, Go, tree-sitter CLI | under `~/tools`, linked into `~/.local/bin` | pinned, sha256 checked |
| Vivify (`viv`, `vivify-server`) | `~/tools/vivify`, linked into `~/.local/bin` | pinned, sha256 checked |
| JetBrainsMono Nerd Font | `~/.local/share/fonts/JetBrainsMonoNerdFont` | pinned, sha256 checked |
| Python provider (pynvim, debugpy) | `~/.local/share/nvim/python/venv` | pip |
| LSP servers, formatters, linters, debug adapters | Mason | package list in `lua/nvim-personal/tools.lua` |
| Treesitter parsers | nvim-treesitter | list in `lua/nvim-personal/parsers.lua` |

Pinned versions and checksums are the `readonly *_VERSION` and `*_SHA256_*`
lines at the top of `bootstrap.sh`.

apt installs runtimes only. Every language server, formatter, linter and debug
adapter comes from Mason. The script runs no global `npm`, `gem`, `cargo` or
`go install` commands.

`~/.bashrc` and `~/.zshrc` (the latter only if it exists or zsh is your login
shell) get a managed block that puts `~/.local/bin` on `PATH`. Anything between
the `# >>> nvim-personal bootstrap >>>` markers is rewritten on each run.

</details>

<details>
<summary><b>Newer Java, Python and Ruby on older releases</b></summary>

jdtls needs Java 25, current djlint needs Python 3.11 and current solargraph
needs Ruby 3.1. Where the system's own runtime is older, the script installs
the pinned upstream release as one transaction:

1. it records which apt packages are installed;
2. it downloads the release (sha256 checked) and unpacks or builds it into
   `~/tools/<runtime>/<version>`, next to any previous version;
3. it validates the result in place: the version must be right and it must do
   real work (compile and run a Java class; create a venv with pip and import
   `ssl`, `sqlite3`, `lzma` and friends; load Ruby's `openssl`, `psych` and
   `zlib`);
4. only then does it point the links in `~/.local/bin` at it and check that
   `PATH` resolves to them.

If any step fails, the links are put back, the new version's directory is
removed and the apt packages that step added (build dependencies) are purged.
Whatever was in use before (an older managed version, or the system runtime)
stays in use, and the run ends with a non-zero exit status naming the failure.
Build output is in `runtime-<name>.log` in the log directory.

Python is installed with `make altinstall`, so it adds `python3.13` and never
replaces the system's `python3`; Mason picks it up for tools that need a newer
Python. Ruby's links do shadow the system `ruby` and `gem`, because that is
what Mason uses to install solargraph. If the Python or Ruby install fails,
the Mason step falls back to the last djlint or solargraph release that
supports the system's version. If Temurin fails, the newest JDK apt has is
installed so that at least `java` exists.

Once installed this way a runtime stays managed: when `bootstrap.sh` pins a
new version, a rerun or `./update.sh` upgrades it with the same validation,
and keeps the old version if the new one fails.

</details>

<details>
<summary><b>Updating in detail</b></summary>

`./update.sh` is `./bootstrap.sh --update`. It:

- runs `git pull` in `~/.config/nvim` (skipped if that is not a git checkout).
  An uncommitted `lazy-lock.json` left by an earlier update would block the
  pull, so it is first saved to the log directory as `lazy-lock.local.json`
  and reset to the committed version;
- continues with `~/.config/nvim/bootstrap.sh`, the script of the config being
  updated, if it differs from the one you ran (for example after the pull
  changed it, or when you run `update.sh` from an older `~/src` checkout), so
  that its pins are the ones applied;
- refreshes the pinned Neovim, Node.js, Go, tree-sitter and Vivify, and the
  Java, Python and Ruby installs described above;
- runs a Lazy sync, which rewrites `lazy-lock.json`;
- updates Mason packages and treesitter parsers, then runs the smoke test.

After an update, review and commit the lockfile:

```bash
git -C ~/.config/nvim diff lazy-lock.json
git -C ~/.config/nvim commit lazy-lock.json -m "Update plugin lockfile"
```

`./update.sh --restore-lock` restores plugins to the versions in the committed
`lazy-lock.json` instead of updating them (an uncommitted lockfile is saved to
the log directory first).

</details>

<details>
<summary><b>Personal settings and --customize</b></summary>

These five settings are yours to change. A new machine gets the defaults:

| Setting | Default | Where it lives |
|---|---|---|
| Terminal font | JetBrainsMono Nerd Font Mono 11 | GNOME Terminal's default profile; Ptyxis (one font for all profiles) |
| Login shell | bash (never changed unless you ask) | `chsh` |
| Leader key | Space | `~/.config/nvim/lua/custom/options.lua` |
| Colorscheme | nightfox | `~/.config/nvim/lua/custom/colorscheme.lua` |
| Hotkeys | the [Hotkeys](#hotkeys) below | `~/.config/nvim/lua/custom/keymaps.lua` |

On a machine that already has its own choices, nothing is thrown away:

- **`./bootstrap.sh` or `./update.sh`** asks about each setting that differs
  from the default: keep yours, or go back to the default.
- **With `--yes`** your choices are kept, and the summary at the end lists
  them.
- **With `--customize`** the script walks through all five once everything is
  installed: it shows the current value and the default, applies what you pick
  (sets the font, runs `chsh`, writes the files in `lua/custom/`), and tells
  you how to change it later. It needs a terminal to answer in.

The terminal font is set on the first run on a machine, even if the terminal
had another font; that font is recorded in
`~/.local/state/nvim-personal/settings`, and `--customize` offers to bring it
back. After that, a font you choose yourself counts as your choice.

`lua/custom/` is gitignored, so `git pull` never touches it, and the scripts
carry it over when they replace `~/.config/nvim`. When you go back to a
default, the file is first copied to
`~/.local/state/nvim-personal/backups/custom-<timestamp>/`.

You can also edit the files in `lua/custom/` yourself. `keymaps.lua` returns a
list of mappings; `false` removes a default mapping:

```lua
return {
  { 'n', '<leader>w', '<cmd>write<CR>', { desc = 'Save file' } },
  { 'n', '<C-d>', false }, -- <C-d> scrolls again instead of going to the definition
}
```

Your hotkeys are applied after the defaults and again whenever a plugin loads,
so they win. `:checkhealth nvim-personal` shows which overrides are in use and
reports a broken `keymaps.lua`.

</details>

<details>
<summary><b>All options</b></summary>

Output of `./bootstrap.sh --help`:

```text
bootstrap.sh - install or update AM-Turing/nvim-personal

Usage:
  ./bootstrap.sh [options]
  ./bootstrap.sh --update [options]     (same as ./update.sh)

General:
  -y, --yes                Non-interactive: accept defaults, never prompt.
                           Personal settings that differ from the defaults
                           (terminal font, login shell, leader key,
                           colorscheme, hotkeys) are kept and listed.
  --customize              After everything is installed, walk through those
                           personal settings (current value and default) and
                           apply what you choose. Needs a terminal.
  --update                Update mode: git pull ~/.config/nvim, refresh the
                           pinned tools, update plugins (rewrites lazy-lock.json),
                           Mason packages and treesitter parsers.
  --restore-lock           With --update: restore plugins to the committed
                           lazy-lock.json instead of updating them (a local,
                           uncommitted lockfile is saved to the log directory).
  --repo-mode ssh|https    Clone method when not run from a checkout.
  --existing-mode backup-replace|upgrade-in-place|skip
                           What to do when ~/.config/nvim already exists and
                           differs from this checkout (default with --yes:
                           backup-replace).

Skip steps:
  --skip-apt               apt packages
  --skip-neovim-install    Neovim release tarball
  --skip-runtimes          Node.js, Go and tree-sitter CLI downloads, and the
                           Java/Python/Ruby installs for releases whose own
                           are too old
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

Examples:
  ./bootstrap.sh
  ./bootstrap.sh --yes --repo-mode https
  ./bootstrap.sh --update --restore-lock
  ./update.sh --customize
```

With `--existing-mode`, `backup-replace` moves the old config to
`~/.config/nvim.backup.<timestamp>` and installs a fresh copy,
`upgrade-in-place` backs it up and then rsyncs the checkout over it
(`--delete`, excluding `.git`), and `skip` leaves `~/.config/nvim` alone.
`lua/custom/` (your overrides) is kept by all three.

</details>

<details>
<summary><b>Terminal font</b></summary>

Neo-tree, lualine, the start screen and nvim-web-devicons use Nerd Font glyphs.
The bootstrap installs JetBrainsMono Nerd Font and, when it runs in a GNOME
desktop session, sets **JetBrainsMono Nerd Font Mono 11** in GNOME Terminal's
default profile and in Ptyxis (whichever are installed). It also works from an
SSH login into a machine where you are logged in on the desktop. See
*Personal settings and --customize* for how a font you pick yourself is kept.

Check that the font is installed:

```bash
fc-list | grep -i "JetBrains.*Nerd"
```

Elsewhere, set it by hand. In GNOME Terminal: **Preferences → your profile →
Text → Custom font**; in Ptyxis, the font setting in its Preferences. Over SSH,
select the font in the terminal on the machine you connect from; that is where
the rendering happens. To skip the font install, pass
`--skip-nerd-font-install`.

</details>

<details>
<summary><b>Troubleshooting</b></summary>

In Neovim:

- `:checkhealth nvim-personal` (alias `:ConfigHealth`) reports on the config,
  runtimes, tools and parsers.
- `:Lazy` shows plugin state, `:Mason` shows tool state, and
  `:checkhealth vim.lsp` shows LSP status.
- `:TSLog` shows treesitter install errors.

Logs from each run are in
`~/.local/state/nvim-personal/logs/<mode>-<timestamp>/` (under
`$XDG_STATE_HOME` if that is set): `plugins.log`, `tools.log`, `parsers.log`,
`smoke.log`, `runtime-<name>.log` and the health reports.

Common problems:

- **Icons look like boxes:** the terminal is not using the Nerd Font. See
  *Terminal font* above.
- **Java, Python or Ruby install failed:** the run says so and was rolled
  back; the reason is in `runtime-<name>.log`. Fix the cause (often a network
  problem) and rerun `./bootstrap.sh`.
- **Vivify does not open:** check that `viv` and `vivify-server` are in
  `~/.local/bin`. If you used `--skip-vivify-install`, rerun `./bootstrap.sh`
  without it.

</details>

<details>
<summary><b>Adding a language</b></summary>

1. Add the Mason package names to `lua/nvim-personal/tools.lua` (registry
   names, as listed by `:Mason`).
2. Add the server to `servers` in `lua/plugins/lsp-config.lua`, the formatter
   to `lua/plugins/formatting.lua` and the linter to `lua/plugins/linting.lua`.
3. For highlighting, add the parser to `lua/nvim-personal/parsers.lua`.
4. Run `./bootstrap.sh` (or restart Neovim) to install them, then check
   `:checkhealth nvim-personal`.

</details>

<details>
<summary><b>Plugins and repository layout</b></summary>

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

```text
.github/workflows/ci.yml        CI: shellcheck, stylua, container tests
bootstrap.sh                    install and update (update.sh runs it with --update)
update.sh                       wrapper for ./bootstrap.sh --update
init.lua                        entry point
lazy-lock.json                  plugin versions
lua/vim-options.lua             options, global keymaps, :ConfigHealth
lua/plugins/*.lua               one file per plugin group
lua/nvim-personal/tools.lua     Mason package list
lua/nvim-personal/parsers.lua   treesitter parser list
lua/nvim-personal/health.lua    :checkhealth nvim-personal
lua/nvim-personal/bootstrap.lua headless steps: plugins, tools, parsers, smoke test
lua/nvim-personal/custom.lua    loads your overrides from lua/custom/ (gitignored)
tests/container-test.sh         bootstrap, rerun and update in a fresh container
tests/runtime-rollback-test.sh  Java/Python/Ruby install and rollback checks
tests/settings-test.sh          font, login shell and lua/custom/ keep/reset/--customize
docs/readme/                    screenshots for this file
```

</details>

<details>
<summary><b>Development and testing</b></summary>

```bash
shellcheck bootstrap.sh update.sh tests/*.sh
stylua --check .
```

`tests/container-test.sh IMAGE [root|user] [repo|config]` needs Docker. It runs
`./bootstrap.sh --yes` twice in a fresh container, then pushes an upstream
commit to a local remote and runs `./update.sh --yes` (which must pull it and
continue with the pulled script) and `./update.sh --yes --restore-lock` (which
must leave plugins and the lockfile at the committed versions). `repo` copies a
checkout to `~/src/nvim-personal`; `config` puts it straight into
`~/.config/nvim`. The working tree is copied as it is, so uncommitted changes
are tested.

```bash
tests/container-test.sh debian:13 user repo
```

`tests/runtime-rollback-test.sh IMAGE` checks the Java/Python/Ruby installs on
releases that need them: a fresh install that fails validation, a real
install, an upgrade that builds but fails validation, and a rerun. After each
failure nothing may be left behind and the previous runtime must still work.

`tests/settings-test.sh IMAGE` installs GNOME Terminal (and Ptyxis where it is
packaged) in a container with a D-Bus session and checks the personal
settings: the first run sets the font, `--yes` keeps every customization
(including `lua/custom/` across `backup-replace` and `upgrade-in-place`), an
interactive run can reset each one, and `--customize` applies its answers
(driven by `expect`).

CI (`.github/workflows/ci.yml`) runs the container test on debian:12,
debian:13, ubuntu:22.04, ubuntu:24.04 and ubuntu:26.10, the rollback test on
debian:12 and ubuntu:22.04, and the settings test on debian:12 and
ubuntu:26.10. All three read `DOCKER_NETWORK` (default `host`) and
`KEEP_LOGS_DIR` (copy the logs there).

</details>

---

## Hotkeys

The leader key is **Space**: `<leader>f` means Space, then f. `<C-n>` means
Ctrl+n. Leader mappings only work in the mode they are defined for, so they
never fire while you type in insert mode.

To change the leader key or any of these, run `./update.sh --customize` or edit
`lua/custom/keymaps.lua`; see *Personal settings and --customize* under
[Learn more](#learn-more). Your changes survive updates.

**Try these first:**

| Key | What happens |
|---|---|
| `<C-p>` | Telescope file picker opens |
| `<C-g>` | Telescope live grep opens |
| `<C-n>` | Neo-tree reveals the current file |
| `<leader>f` | The file is formatted |
| `<leader>l` | The file is linted |
| `<leader>db` | A breakpoint toggles |
| `<leader>gs` | The Git hunk is staged |
| `<leader>mp` | Vivify opens a Markdown preview |

### General and LSP

<sub>`lua/vim-options.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `<C-n>` | Normal | Reveal current file in Neo-tree |
| `<C-k>` | Normal | Show LSP hover documentation |
| `<C-d>` | Normal | Go to LSP definition |
| `<C-a>` | Normal / Visual | Show LSP code actions |
| `:ConfigHealth` | Command | Same as `:checkhealth nvim-personal` |

### Find (Telescope)

<sub>`lua/plugins/telescope.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `<C-p>` | Normal | Find files |
| `<C-g>` | Normal | Live grep |
| `<C-b>` | Normal | List open buffers |
| `<C-h>` | Normal | Search help tags |

### Format, lint and preview

<sub>`lua/plugins/formatting.lua`, `lua/plugins/linting.lua`, `lua/plugins/vivify.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `<leader>f` | Normal / Visual | Format the file or the selected range (also runs on save) |
| `<leader>l` | Normal | Lint the file (also runs on BufEnter, BufWritePost and InsertLeave) |
| `<leader>mp` | Normal | Open the Vivify Markdown preview (or `:Vivify`) |

### File explorer (Neo-tree)

<sub>`lua/plugins/neotree.lua`. These keys work while the Neo-tree window is focused.</sub>

| Key | Action | Key | Action |
|---|---|---|---|
| `o` / `<Enter>` | Open file or directory | `a` | Add file or directory |
| `s` | Open in horizontal split | `d` | Delete |
| `v` | Open in vertical split | `r` | Rename |
| `t` | Open in new tab | `y` | Copy to clipboard |
| `C` | Close node | `x` | Cut to clipboard |
| `z` | Close all nodes | `p` | Paste from clipboard |
| `R` | Refresh | `q` | Close Neo-tree |

### Git (gitsigns)

<sub>`lua/plugins/gitsigns.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `]c` / `[c` | Normal | Next / previous Git change |
| `<leader>gs` | Normal / Visual | Stage hunk or selected lines |
| `<leader>gr` | Normal / Visual | Reset hunk or selected lines |
| `<leader>gS` | Normal | Stage the whole buffer |
| `<leader>gR` | Normal | Reset the whole buffer |
| `<leader>gu` | Normal | Stage hunk; on a staged hunk, unstage it |
| `<leader>gp` | Normal | Preview hunk |
| `<leader>gb` | Normal | Blame current line |
| `<leader>gd` | Normal | Diff against the index |
| `<leader>gD` | Normal | Diff against the last commit |
| `<leader>gtb` | Normal | Toggle current-line blame |
| `<leader>gtd` | Normal | Preview hunk inline, with deleted lines |

### Debugging (DAP)

<sub>`lua/plugins/debug.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `<F5>` | Normal | Start / continue |
| `<F1>` | Normal | Step into |
| `<F2>` | Normal | Step over |
| `<F3>` | Normal | Step out |
| `<leader>db` | Normal | Toggle breakpoint |
| `<leader>dB` | Normal | Set conditional breakpoint |
| `<leader>du` | Normal | Toggle the DAP UI |
| `<leader>dr` | Normal | Open the DAP REPL |
| `<leader>dl` | Normal | Run the last debug session |
| `<leader>dt` | Normal | Terminate the session |

### Code text objects and motions (treesitter)

<sub>`lua/plugins/treesitter.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `af` / `if` | Visual / Operator-pending | Outer / inner function |
| `ac` / `ic` | Visual / Operator-pending | Outer / inner class |
| `aa` / `ia` | Visual / Operator-pending | Outer / inner parameter |
| `]f` / `[f` | Normal | Next / previous function start |
| `]F` / `[F` | Normal | Next / previous function end |
| `]]` / `[[` | Normal | Next / previous class start |
| `][` / `[]` | Normal | Next / previous class end |

`]c` and `[c` are Git changes, not treesitter motions.

### Completion and snippets

<sub>`lua/plugins/completions.lua`</sub>

| Key | Mode | Action |
|---|---|---|
| `<C-Space>` | Insert | Open the completion menu |
| `<Enter>` | Insert | Confirm the selected item |
| `<Tab>` / `<S-Tab>` | Insert / Select | Next / previous item, or jump forward / back in a snippet |
| `<C-e>` | Insert | Close the menu |
| `<C-b>` / `<C-f>` | Insert | Scroll the documentation up / down |

Brackets and quotes close automatically (nvim-autopairs), including after a
completion is confirmed. The start screen, indent guides, statusline and
colorscheme have no hotkeys of their own.

---

## About

nvim-personal is made by **A.M. Turing**, starting from
[kickstart.nvim](https://github.com/nvim-lua/kickstart.nvim), and released under
the MIT Licence. See [LICENSE.md](LICENSE.md).
