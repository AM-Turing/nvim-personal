#!/usr/bin/env bash
set -euo pipefail

# tests/settings-test.sh IMAGE
#
# Check how bootstrap.sh treats personal settings (terminal font, login shell,
# leader key, colorscheme, hotkeys) in a Docker container that has GNOME
# Terminal (and Ptyxis where the release packages it) and a D-Bus session, as
# a non-root user with sudo:
#
#   1. first deployment, --yes: the default font is set on every terminal and
#      the previous font recorded; a rerun changes nothing;
#   2. the user customizes everything, then --yes runs with backup-replace and
#      upgrade-in-place: everything is kept, lua/custom/ survives, and the
#      summary lists the customizations;
#   3. an interactive run that answers "no" to every keep question: all back to
#      the defaults, with copies of the override files saved;
#   4. --customize (driven by expect): font size, login shell, leader key and
#      colorscheme are changed as chosen, and Neovim picks them up;
#   5. --yes after that keeps the --customize choices.
#
# Heavy steps (Mason, parsers, runtimes) are skipped; plugins are installed,
# since the colorscheme and leader checks load the config.
#
# Environment: DOCKER_NETWORK (default host), KEEP_LOGS_DIR (copy logs here).

image="${1:?usage: $0 IMAGE}"
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

git -C "$repo_root" ls-files -z --cached --others --exclude-standard |
  grep -zv -e '^\.claude/' -e '^\.handoff/' -e '^HANDOFF_PROMPT\.md$' |
  tar -C "$repo_root" --null -T - -czf "$work/src.tgz"

# expect script: answer "n" to every "Keep yours?" question.
cat >"$work/reset.exp" <<'EOF'
set timeout 1800
spawn {*}$argv
expect {
  -re {Keep yours\? \[Y/n\] $} { send "n\r"; exp_continue }
  eof
}
catch wait result
exit [lindex $result 3]
EOF

# expect script for --customize: picks menu entries by label, per section.
cat >"$work/customize.exp" <<'EOF'
set timeout 1800
set section ""
set opts {}
array set want {
  "GNOME Terminal font" {in another size}
  "Login shell"         {^zsh}
  "Leader key"          {^, \(comma\)}
  "Colorscheme"         {^Another one}
  "Hotkeys"             {^Add or change hotkeys}
}
spawn {*}$argv
expect {
  -re {\n(GNOME Terminal font|Ptyxis font|Login shell|Leader key|Colorscheme|Hotkeys): } {
    set section $expect_out(1,string); set opts {}; exp_continue
  }
  -re {\n  ([0-9])\) ([^\r\n]*)} {
    lappend opts $expect_out(1,string) $expect_out(2,string); exp_continue
  }
  -re {Choose \[1-[0-9]\]: (\[1\] )?$} {
    set pick 1
    if {[info exists want($section)]} {
      set pick ""
      foreach {n label} $opts { if {[regexp -- $want($section) $label]} { set pick $n; break } }
      if {$pick eq ""} { puts "\nTEST: no option matching '$want($section)' in $section: $opts"; exit 3 }
    }
    send "$pick\r"; set opts {}; exp_continue
  }
  -re {Size: \[[0-9.]+\] $} { send "13\r"; exp_continue }
  -re {Name: $}              { send "dayfox\r"; exp_continue }
  -re {Personal hotkeys, kept} {
    # Neovim is editing keymaps.lua: add one entry inside `return { }`, save,
    # quit. Only once: a screen redraw can show the header again.
    if {[info exists edited]} { exp_continue }
    set edited 1
    sleep 2
    send "\033:call append(line('\$') - 1, \"  { 'n', '<leader>w', '<cmd>write<CR>', { desc = 'Save' } },\")\r"
    send ":wq\r"
    exp_continue
  }
  eof
}
catch wait result
exit [lindex $result 3]
EOF

cat >"$work/run.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update -qq
apt-get install -y -qq --no-install-recommends sudo dbus libglib2.0-bin dconf-cli \
  dconf-gsettings-backend gnome-terminal expect fonts-dejavu-core >/dev/null
apt-cache show ptyxis >/dev/null 2>&1 && apt-get install -y -qq --no-install-recommends ptyxis >/dev/null
useradd -m -s /bin/bash tester
echo 'tester ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/tester
home=/home/tester
src="$home/src/nvim-personal"
mkdir -p "$src"
tar -xzf /work/src.tgz -C "$src"
cp /work/*.exp "$home/"
chown -R tester:tester "$home"

flags="--skip-runtimes --skip-mason --skip-treesitter --skip-validation --skip-vivify-install --skip-python"
# Every command runs in a D-Bus session; dconf keeps the values on disk between them.
as_tester() { sudo -u tester -H dbus-run-session -- bash -c "export PATH=\$HOME/.local/bin:\$PATH; $1"; }
save_logs() {
  cp -r "$home/.local/state/nvim-personal/logs" /work/logs 2>/dev/null || true
  chmod -R a+rwX /work/logs 2>/dev/null || true
}
fail() {
  echo "FAIL: $*"
  save_logs
  exit 1
}
ok() { echo "ok: $*"; }

GT='org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:b1dcc9dd-5262-4d8d-a863-c897e6d979b9/'
DEFAULT="JetBrainsMono Nerd Font Mono 11"
gt_font() { as_tester "gsettings get '$GT' font; gsettings get '$GT' use-system-font" | tr '\n' ' '; }
ptyxis_font() { as_tester "gsettings get org.gnome.Ptyxis font-name; gsettings get org.gnome.Ptyxis use-system-font" | tr '\n' ' '; }
has_ptyxis() { as_tester "gsettings list-schemas" | grep -qx org.gnome.Ptyxis; }
login() { getent passwd tester | cut -d: -f7; }
nvim_state() { as_tester "nvim --headless -c 'lua io.stdout:write(vim.g.mapleader .. \"|\" .. vim.g.colors_name)' -c 'qall!' 2>/dev/null"; }
custom="$home/.config/nvim/lua/custom"
record="$home/.local/state/nvim-personal/settings"

expect_gt() { [[ "$(gt_font)" == "'$1' false " ]] || fail "$2: GNOME Terminal font is $(gt_font), expected '$1' false"; }

run_yes() {
  echo "=================== $1: ./bootstrap.sh --yes $2"
  as_tester "cd '$src' && ./bootstrap.sh --yes $flags $2" >"/work/$1.out" 2>&1 || {
    tail -n 40 "/work/$1.out"
    fail "$1 exited non-zero"
  }
  sed -n '/^Personal settings:/,$p' "/work/$1.out"
}

has_ptyxis && echo "Ptyxis: installed" || echo "Ptyxis: not packaged here"
echo "before: GNOME Terminal $(gt_font)"

# --- 1. first deployment ------------------------------------------------------
run_yes s1 ""
expect_gt "$DEFAULT" s1
grep -q '^font.gnome-terminal.previous=system font' "$record" || fail "s1: previous font not recorded: $(cat "$record")"
if has_ptyxis; then
  [[ "$(ptyxis_font)" == "'$DEFAULT' false " ]] || fail "s1: Ptyxis font is $(ptyxis_font)"
fi
[[ "$(login)" == /bin/bash ]] || fail "s1: login shell changed to $(login)"
[[ ! -e "$custom" ]] || fail "s1: lua/custom/ should not exist"
ok "s1 first deployment sets the default font and records the previous one"

run_yes s1b ""
grep -q "GNOME Terminal font: $DEFAULT (default)" /work/s1b.out || fail "s1b: expected the font reported as default"
grep -q "set to" /work/s1b.out && fail "s1b: rerun changed a setting"
ok "s1b rerun changes nothing"

# --- 2. user customizations survive --yes -------------------------------------
as_tester "gsettings set '$GT' font 'DejaVu Sans Mono 13'"
apt-get install -y -qq --no-install-recommends zsh >/dev/null
chsh -s /usr/bin/zsh tester
mkdir -p "$custom"
printf 'vim.g.mapleader = vim.fn.nr2char(44) -- nvim-personal:leader\nvim.g.maplocalleader = vim.fn.nr2char(44) -- nvim-personal:leader\n' >"$custom/options.lua"
printf "vim.cmd.colorscheme 'dayfox' -- nvim-personal:colorscheme\n" >"$custom/colorscheme.lua"
printf "return {\n  { 'n', '<leader>w', '<cmd>write<CR>', { desc = 'Save' } },\n}\n" >"$custom/keymaps.lua"
chown -R tester:tester "$custom"
cp -a "$custom" /tmp/custom.orig

echo "# local change" >>"$src/README.md" # the config now differs: --yes means backup-replace
run_yes s2 ""
ls -d "$home"/.config/nvim.backup.* >/dev/null 2>&1 || fail "s2: expected backup-replace to run"
diff -r /tmp/custom.orig "$custom" || fail "s2: lua/custom/ changed after backup-replace"
expect_gt "DejaVu Sans Mono 13" s2
[[ "$(login)" == /usr/bin/zsh ]] || fail "s2: login shell is $(login)"
for item in "GNOME Terminal font: DejaVu Sans Mono 13" "Login shell: zsh" "Leader key: ," "Colorscheme: dayfox" "Hotkeys: your lua/custom/keymaps.lua"; do
  grep -qF -- "- $item" /work/s2.out || fail "s2: summary does not list '$item' as kept"
done
grep -q 'nvim-personal' "$home/.zshrc" || fail "s2: no PATH block in ~/.zshrc for the zsh login shell"
[[ "$(nvim_state)" == ",|dayfox" ]] || fail "s2: Neovim reports $(nvim_state)"
ok "s2 --yes keeps every customization across backup-replace"

echo "# another local change" >>"$src/README.md"
run_yes s2b "--existing-mode upgrade-in-place"
diff -r /tmp/custom.orig "$custom" || fail "s2b: lua/custom/ changed after upgrade-in-place"
ok "s2b lua/custom/ survives upgrade-in-place"

# --- 3. interactive: reset everything ------------------------------------------
echo "=================== s3: interactive, answer no to every keep question"
as_tester "cd '$src' && expect ~/reset.exp ./bootstrap.sh $flags" >/work/s3.out 2>&1 || {
  tail -n 40 /work/s3.out
  fail "s3 exited non-zero"
}
[[ "$(grep -c 'Keep yours?' /work/s3.out)" == 5 ]] || fail "s3: expected 5 keep questions, got $(grep -c 'Keep yours?' /work/s3.out)"
expect_gt "$DEFAULT" s3
[[ "$(login)" == /bin/bash ]] || fail "s3: login shell is $(login)"
[[ -z "$(ls -A "$custom" 2>/dev/null)" ]] || fail "s3: lua/custom/ still has $(ls "$custom")"
for f in options.lua colorscheme.lua keymaps.lua; do
  ls "$home"/.local/state/nvim-personal/backups/custom-*/"$f" >/dev/null 2>&1 || fail "s3: no saved copy of $f"
done
[[ "$(nvim_state)" == " |nightfox" ]] || fail "s3: Neovim reports '$(nvim_state)'"
ok "s3 interactive reset restores every default and keeps copies"

# --- 4. --customize -------------------------------------------------------------
echo "=================== s4: --customize"
as_tester "cd '$src' && expect ~/customize.exp ./bootstrap.sh --yes --customize $flags" >/work/s4.out 2>&1 || {
  tail -n 60 /work/s4.out
  fail "s4 exited non-zero"
}
expect_gt "JetBrainsMono Nerd Font Mono 13" s4
if has_ptyxis; then
  [[ "$(ptyxis_font)" == "'$DEFAULT' false " ]] || fail "s4: Ptyxis font changed to $(ptyxis_font)"
fi
[[ "$(login)" == */zsh ]] || fail "s4: login shell is $(login)"
[[ "$(nvim_state)" == ",|dayfox" ]] || fail "s4: Neovim reports '$(nvim_state)'"
grep -qF "'<leader>w'" "$custom/keymaps.lua" || fail "s4: the hotkey added in Neovim is not in keymaps.lua"
saved="$(as_tester "nvim --headless -c 'lua io.stdout:write(vim.fn.maparg(\",w\", \"n\", false, true).desc or \"none\")' -c 'qall!' 2>/dev/null")"
[[ "$saved" == "Save" ]] || fail "s4: ,w is mapped to '$saved', expected the new hotkey"
grep -q "Hotkeys: defaults plus" /work/s4.out || fail "s4: summary does not mention the new hotkeys"
ok "s4 --customize applies font size, login shell, leader key, colorscheme and an edited hotkey"

# --- 5. --yes keeps the --customize choices --------------------------------------
run_yes s5 ""
expect_gt "JetBrainsMono Nerd Font Mono 13" s5
[[ "$(login)" == */zsh ]] || fail "s5: login shell is $(login)"
[[ "$(nvim_state)" == ",|dayfox" ]] || fail "s5: Neovim reports '$(nvim_state)'"
grep -qF -- "- Hotkeys: your lua/custom/keymaps.lua" /work/s5.out || fail "s5: hotkeys not listed as kept"
ok "s5 --yes keeps the --customize choices"

save_logs
echo "=== all settings scenarios passed"
EOF
chmod +x "$work/run.sh"

status=0
docker run --rm --network "${DOCKER_NETWORK:-host}" -v "$work:/work" "$image" /work/run.sh || status=$?
if [[ -n "${KEEP_LOGS_DIR:-}" ]]; then
  mkdir -p "$KEEP_LOGS_DIR"
  cp -r "$work"/logs "$work"/*.out "$KEEP_LOGS_DIR/" 2>/dev/null || true
fi
exit "$status"
