#!/usr/bin/env bash
set -euo pipefail

# bootstrap.sh
#
# Install AM-Turing/nvim-personal on a Debian or Ubuntu machine, or update an
# existing install (--update, which is what update.sh runs).
#
# Supported: Debian 12/13, Ubuntu 22.04/24.04/26.10 on x86_64 (tested) and arm64
# (untested; Vivify is skipped there because it ships x86_64 binaries only).
#
# What it installs:
#   - apt packages: build tools, git/curl, ripgrep/fd, Python venv, Ruby,
#     luarocks, a JDK (25 preferred, for jdtls) and clipboard/font helpers
#   - pinned, checksum-verified downloads under ~/tools, linked into ~/.local/bin:
#     Neovim, Node.js, Go, the tree-sitter CLI and Vivify
#   - JetBrainsMono Nerd Font
#   - the Neovim Python provider venv (pynvim, debugpy)
#   - this config into ~/.config/nvim, then, headlessly: plugins restored from
#     lazy-lock.json, every Mason package in lua/nvim-personal/tools.lua,
#     every parser in lua/nvim-personal/parsers.lua, and a smoke test
#
# LSP servers, formatters, linters and debug adapters all come from Mason;
# this script only provides the runtimes Mason needs.
#
# Logs of the headless steps go to ~/.local/state/nvim-personal/logs/.

# ---------------------------------------------------------------------------
# Pinned versions. To upgrade, change the version and every matching sha256.
# Checksums come from the upstream release pages (GitHub shows them per asset).
# ---------------------------------------------------------------------------

readonly NVIM_VERSION="v0.12.6"
readonly NVIM_SHA256_x86_64="474430d53e6264f6d6dd18db42d6dc9df3a1b56ca9e88a325bbf860e1a811d87"
readonly NVIM_SHA256_arm64="8f1f64a0bdb97247034038c3823c6cbad5bdf9ecd5751b85494b71c3ee04c815"

readonly NODE_VERSION="v24.22.3"
readonly NODE_SHA256_x64="4f2b175a6d53a5c617a80dba2676238a0688cef28c6da4eba35c7d844e66fcfb"
readonly NODE_SHA256_arm64="6e51a2ada00f0011cc266f65d98922b403d7ad88f809ca2aa615a5fe1ce6e86c"

readonly GO_VERSION="1.27.4"
readonly GO_SHA256_amd64="7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840"
readonly GO_SHA256_arm64="3392582988a273a87ab5043ee1b2c9c17a2c3c00580bf9326c47a2e0aaaeac92"

readonly TREE_SITTER_VERSION="v0.27.2"
readonly TREE_SITTER_SHA256_x64="7ed56d152c52437397b9fcaa43cf341f49933cecc1ca291843f0d347c6e2cb3a"
readonly TREE_SITTER_SHA256_arm64="34fcc5c4fa7bdd2058a2a45a03b6eb9a49b03a93b6d52ec750f99b1516d98d33"

readonly VIVIFY_VERSION="v0.14.0"
readonly VIVIFY_SHA256="f88696eec6eb9f10a0ca7ac4a1803d5617e31b8b65b831f992108f983ed8b1b2"

# Language runtimes, installed only where the distro's own is too old (see
# "Language runtimes" below): jdtls needs Java 25, current djlint Python 3.11,
# current solargraph Ruby 3.1. Each comes from the project's official release.
readonly JAVA_MIN_MAJOR=25
readonly TEMURIN_VERSION="25.0.5.1+2" # Eclipse Adoptium Temurin JDK
readonly TEMURIN_SHA256_x64="760f91b22c3efc9bd1b64ff950598231be82928cc807e30691a0e7a2995a62c0"
readonly TEMURIN_SHA256_aarch64="c37879e0d08eeb1baa69fcbb7758cd455b7b1c0ceab1e2a136ccb1713c530984"

readonly PYTHON_MIN="3.11"
readonly PYTHON_VERSION="3.13.18" # python.org source release
readonly PYTHON_SHA256="abb0102e6d4ae027509bcb82327d9dd85515b44a3ba8ad538cfc5e9847029f68"

readonly RUBY_MIN="3.1"
readonly RUBY_VERSION="3.4.9" # ruby-lang.org source release
readonly RUBY_SHA256="7bb4d4f5e807cc27251d14d9d6086d182c5b25875191e44ab15b709cd7a7dd9c"

readonly NERD_FONTS_VERSION="v3.5.1"
readonly NERD_FONT_SHA256="04d5e8f903693f9dd13e16f867e994834e681eb3c72c0d337a770dcda09010cf"

# Personal settings a new machine gets (see "Personal settings" below). Choices
# a machine already has are kept or reset only when the user says so.
readonly DEFAULT_TERMINAL_FONT="JetBrainsMono Nerd Font Mono 11" # GNOME Terminal / Ptyxis
readonly DEFAULT_LOGIN_SHELL="bash"
readonly DEFAULT_LEADER=" " # Space; also set in init.lua
readonly DEFAULT_COLORSCHEME="nightfox"

# ---------------------------------------------------------------------------

readonly SSH_REPO="git@github.com:AM-Turing/nvim-personal.git"
readonly HTTPS_REPO="https://github.com/AM-Turing/nvim-personal.git"

readonly NVIM_CONFIG_DIR="$HOME/.config/nvim"
readonly NVIM_PYTHON_VENV="$HOME/.local/share/nvim/python/venv"
readonly LOCAL_BIN="$HOME/.local/bin"
readonly TOOLS_DIR="$HOME/tools"
readonly FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
readonly STATE_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/nvim-personal"
readonly LOG_ROOT="$STATE_ROOT/logs"
readonly SETTINGS_RECORD="$STATE_ROOT/settings"
readonly CUSTOM_DIR="$NVIM_CONFIG_DIR/lua/custom" # personal overrides, gitignored

# Resolved before anything can change directory.
SCRIPT_PATH="${BASH_SOURCE[0]}"
SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd -P)"
readonly SCRIPT_PATH SCRIPT_DIR
readonly ORIGINAL_ARGS=("$@")

MODE="install"
REPO_MODE=""
EXISTING_MODE=""
ASSUME_YES="false"
RESTORE_LOCK="false"
CUSTOMIZE="false"

SKIP_APT="false"
SKIP_NEOVIM_INSTALL="false"
SKIP_RUNTIMES="false"
SKIP_VIVIFY_INSTALL="false"
SKIP_NERD_FONT_INSTALL="false"
SKIP_PYTHON="false"
SKIP_REPO="false"
SKIP_PLUGINS="false"
SKIP_MASON="false"
SKIP_TREESITTER="false"
SKIP_VALIDATION="false"

FAILURES=()
WORK_DIR=""
LOG_DIR=""
SUDO=()

log() { printf '\n[+] %s\n' "$*" >&2; }
warn() { printf '\n[!] %s\n' "$*" >&2; }
die() {
  printf '\n[ERROR] %s\n' "$*" >&2
  exit 1
}
fail_step() {
  FAILURES+=("$1")
  warn "$1"
}

usage() {
  cat <<'EOF'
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
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes | -y) ASSUME_YES="true" ;;
    --update) MODE="update" ;;
    --restore-lock) RESTORE_LOCK="true" ;;
    --customize) CUSTOMIZE="true" ;;
    --repo-mode)
      REPO_MODE="${2:-}"
      [[ "$REPO_MODE" == "ssh" || "$REPO_MODE" == "https" ]] || die "--repo-mode must be ssh or https"
      shift
      ;;
    --existing-mode)
      EXISTING_MODE="${2:-}"
      [[ "$EXISTING_MODE" =~ ^(backup-replace|upgrade-in-place|skip)$ ]] ||
        die "--existing-mode must be backup-replace, upgrade-in-place, or skip"
      shift
      ;;
    --skip-apt) SKIP_APT="true" ;;
    --skip-neovim-install | --skip-neovim) SKIP_NEOVIM_INSTALL="true" ;;
    --skip-runtimes) SKIP_RUNTIMES="true" ;;
    --skip-vivify-install) SKIP_VIVIFY_INSTALL="true" ;;
    --skip-nerd-font-install) SKIP_NERD_FONT_INSTALL="true" ;;
    --skip-python) SKIP_PYTHON="true" ;;
    --skip-repo) SKIP_REPO="true" ;;
    --skip-lazy) SKIP_PLUGINS="true" ;;
    --skip-mason) SKIP_MASON="true" ;;
    --skip-treesitter) SKIP_TREESITTER="true" ;;
    --skip-validation) SKIP_VALIDATION="true" ;;
    --skip-node-globals | --skip-rust | --skip-go | --skip-gem | --skip-node | --skip-markdown-preview)
      warn "$1 is no longer needed (those tools are installed by Mason) and is ignored."
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "Unknown argument: $1 (see --help)" ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

confirm() {
  local prompt="$1" default="${2:-n}"
  if [[ "$ASSUME_YES" == "true" ]]; then
    [[ "$default" =~ ^[Yy]$ ]]
    return
  fi
  local suffix="[y/N]" answer
  [[ "$default" =~ ^[Yy]$ ]] && suffix="[Y/n]"
  read -r -p "$prompt $suffix " answer
  [[ "${answer:-$default}" =~ ^[Yy]$ ]]
}

same_path() {
  [[ -e "$1" && -e "$2" ]] || return 1
  [[ "$(cd -- "$1" && pwd -P)" == "$(cd -- "$2" && pwd -P)" ]]
}

is_config_checkout() {
  [[ -f "$1/init.lua" && -f "$1/lua/nvim-personal/bootstrap.lua" ]]
}

# fetch_verified URL SHA256 DEST: download to DEST and verify its checksum.
# Returns non-zero (and removes DEST) on failure.
fetch_verified() {
  local url="$1" sha="$2" dest="$3"
  log "Downloading $url"
  # --retry-all-errors: GitHub's release CDN sometimes answers with a
  # non-standard status (seen: 618) that plain --retry treats as permanent.
  # Safe to retry anything, since the checksum is verified below.
  if ! curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors -o "$dest" "$url"; then
    warn "Download failed: $url"
    rm -f "$dest"
    return 1
  fi
  if ! printf '%s  %s\n' "$sha" "$dest" | sha256sum -c --status; then
    warn "Checksum mismatch for $url (expected $sha, got $(sha256sum "$dest" | cut -d' ' -f1))"
    rm -f "$dest"
    return 1
  fi
}

# download URL SHA256 DEST: like fetch_verified, but a failure is fatal.
download() {
  fetch_verified "$@" || die "Could not download a verified copy of $1"
}

# install_archive LABEL URL SHA TARGET_DIR [tar options...]
# Extract a verified tarball into TARGET_DIR. The existing install is only
# replaced after the new one has been downloaded, verified and unpacked, and
# the step is skipped when TARGET_DIR already holds this exact archive.
install_archive() {
  local label="$1" url="$2" sha="$3" target="$4"
  shift 4
  local marker="$target/.nvim-personal-sha256"

  if [[ -f "$marker" && "$(cat "$marker")" == "$sha" ]]; then
    log "$label already installed ($target)"
    return 0
  fi

  local archive
  archive="$WORK_DIR/$(basename "$url")"
  download "$url" "$sha" "$archive"

  local staging="$target.new.$$"
  rm -rf "$staging"
  mkdir -p "$staging"
  tar -xf "$archive" -C "$staging" "$@" || die "Could not extract $archive"
  printf '%s\n' "$sha" >"$staging/.nvim-personal-sha256"

  rm -rf "$target"
  mv "$staging" "$target"
  log "$label installed to $target"
}

link_bin() {
  mkdir -p "$LOCAL_BIN"
  ln -sfn "$1" "$LOCAL_BIN/$2"
}

version_at_least() {
  # version_at_least HAVE WANT (dotted numbers)
  [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" == "$2" ]]
}

# ---------------------------------------------------------------------------
# Preflight
# ---------------------------------------------------------------------------

detect_arch() {
  case "$(uname -m)" in
    x86_64 | amd64)
      NVIM_ARCH="x86_64" NODE_ARCH="x64" GO_ARCH="amd64" TS_ARCH="x64" TEMURIN_ARCH="x64"
      NVIM_SHA256="$NVIM_SHA256_x86_64" NODE_SHA256="$NODE_SHA256_x64"
      GO_SHA256="$GO_SHA256_amd64" TREE_SITTER_SHA256="$TREE_SITTER_SHA256_x64"
      TEMURIN_SHA256="$TEMURIN_SHA256_x64"
      ;;
    aarch64 | arm64)
      NVIM_ARCH="arm64" NODE_ARCH="arm64" GO_ARCH="arm64" TS_ARCH="arm64" TEMURIN_ARCH="aarch64"
      NVIM_SHA256="$NVIM_SHA256_arm64" NODE_SHA256="$NODE_SHA256_arm64"
      GO_SHA256="$GO_SHA256_arm64" TREE_SITTER_SHA256="$TREE_SITTER_SHA256_arm64"
      TEMURIN_SHA256="$TEMURIN_SHA256_aarch64"
      warn "arm64 support is untested. Vivify is x86_64-only and will be skipped; some Mason packages may lack arm64 builds."
      ;;
    *)
      die "Unsupported architecture: $(uname -m). This script supports x86_64 and arm64 (aarch64)."
      ;;
  esac
}

detect_distro() {
  local id="" id_like="" pretty=""
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    id="$(. /etc/os-release && printf '%s' "${ID:-}")"
    # shellcheck disable=SC1091
    id_like="$(. /etc/os-release && printf '%s' "${ID_LIKE:-}")"
    # shellcheck disable=SC1091
    pretty="$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-}")"
  fi
  log "System: ${pretty:-unknown} ($(uname -m))"
  if [[ "$SKIP_APT" != "true" ]]; then
    [[ "$id" == "debian" || "$id" == "ubuntu" || " $id_like " == *" debian "* || " $id_like " == *" ubuntu "* ]] ||
      warn "This script targets Debian and Ubuntu; ${pretty:-this system} is untested."
    command -v apt-get >/dev/null 2>&1 || die "apt-get not found. Use a Debian/Ubuntu system or pass --skip-apt."
  fi
}

detect_privileges() {
  if [[ "$EUID" -eq 0 ]]; then
    if [[ -n "${SUDO_USER:-}" && "$HOME" != "$(getent passwd root | cut -d: -f6)" ]]; then
      die "Run this script as your normal user, not with 'sudo -E'; it calls sudo itself where needed."
    fi
    [[ "$SKIP_APT" == "true" ]] || log "Running as root: installing for root ($HOME)."
    SUDO=()
    return
  fi

  [[ "$SKIP_APT" == "true" ]] && return

  if ! command -v sudo >/dev/null 2>&1; then
    die "Installing apt packages needs root, and sudo is not installed.
Either run this script as root, or install sudo and add yourself to the sudo group:
  su -c 'apt-get install -y sudo && usermod -aG sudo $(id -un)'   # then log out and back in
or install the packages yourself and rerun with --skip-apt."
  fi
  SUDO=(sudo)
}

# ---------------------------------------------------------------------------
# apt
# ---------------------------------------------------------------------------

# The script cannot work without these.
readonly APT_REQUIRED=(
  ca-certificates curl git tar gzip xz-utils unzip rsync
  build-essential
  python3 python3-venv
)

# Useful, but a missing one only degrades part of the setup.
readonly APT_OPTIONAL=(
  ripgrep fd-find jq tree wget
  xclip wl-clipboard fontconfig
  python3-dev
  ruby-full libyaml-dev # libyaml-dev: solargraph builds psych from source
  lua5.1 liblua5.1-0-dev luarocks
)

# jdtls (the Java LSP) needs Java 25. apt installs it where the release has it;
# elsewhere ensure_java installs Temurin, and only if that fails does the newest
# older JDK from apt go in, so that at least `java` exists.
readonly JDK_APT="openjdk-25-jdk-headless"
readonly JDK_FALLBACK_CANDIDATES=(openjdk-21-jdk-headless openjdk-17-jdk-headless default-jdk-headless)

# Headers for building Python and Ruby from source (ensure_python, ensure_ruby).
readonly PYTHON_BUILD_DEPS=(libssl-dev zlib1g-dev libffi-dev libbz2-dev liblzma-dev libsqlite3-dev
  libreadline-dev libncurses-dev uuid-dev libgdbm-dev)
readonly RUBY_BUILD_DEPS=(libssl-dev zlib1g-dev libffi-dev libyaml-dev libreadline-dev libgmp-dev)

apt_get() {
  "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get "$@"
}

apt_has_candidate() {
  local candidate
  candidate="$(apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2}')"
  [[ -n "$candidate" && "$candidate" != "(none)" ]]
}

install_apt_dependencies() {
  if [[ "$SKIP_APT" == "true" ]]; then
    warn "Skipping apt packages."
    return
  fi

  log "Updating apt package lists"
  apt_get update || die "apt-get update failed."

  log "Installing required apt packages"
  apt_get install -y --no-install-recommends "${APT_REQUIRED[@]}" ||
    die "Could not install required packages: ${APT_REQUIRED[*]}"

  local available=() unavailable=() failed=() pkg
  for pkg in "${APT_OPTIONAL[@]}"; do
    if apt_has_candidate "$pkg"; then available+=("$pkg"); else unavailable+=("$pkg"); fi
  done

  if apt_has_candidate "$JDK_APT"; then
    available+=("$JDK_APT")
  else
    log "Java $JAVA_MIN_MAJOR is not packaged for this release; it will be installed from Eclipse Adoptium (Temurin)."
  fi

  log "Installing optional apt packages: ${available[*]}"
  if ! apt_get install -y "${available[@]}"; then
    warn "Installing optional packages together failed; retrying one at a time."
    for pkg in "${available[@]}"; do
      apt_get install -y "$pkg" || failed+=("$pkg")
    done
  fi

  if ((${#unavailable[@]} + ${#failed[@]} > 0)); then
    warn "Optional packages not installed: ${unavailable[*]} ${failed[*]}
The related features (e.g. Ruby/Lua/Java language tools) may not work."
  fi
}

# ---------------------------------------------------------------------------
# Pinned downloads
# ---------------------------------------------------------------------------

install_neovim() {
  if [[ "$SKIP_NEOVIM_INSTALL" == "true" ]]; then
    warn "Skipping Neovim install."
    return
  fi

  local name="nvim-linux-${NVIM_ARCH}"
  local target="$TOOLS_DIR/neovim/$name-$NVIM_VERSION"

  install_archive "Neovim $NVIM_VERSION" \
    "https://github.com/neovim/neovim/releases/download/$NVIM_VERSION/$name.tar.gz" \
    "$NVIM_SHA256" "$target" --strip-components=1

  "$target/bin/nvim" --version >/dev/null || die "The downloaded Neovim does not run."
  link_bin "$target/bin/nvim" nvim

  # Remove other versions, including the old unversioned layout.
  find "$TOOLS_DIR/neovim" -mindepth 1 -maxdepth 1 ! -path "$target" -exec rm -rf {} +
  log "$("$LOCAL_BIN/nvim" --version | head -n1) -> $LOCAL_BIN/nvim"
}

install_runtimes() {
  if [[ "$SKIP_RUNTIMES" == "true" ]]; then
    warn "Skipping Node.js, Go and tree-sitter CLI. Mason and parser installs need node >= 20, go >= 1.21 and tree-sitter >= 0.26.1 on PATH."
    return
  fi

  install_archive "Node.js $NODE_VERSION" \
    "https://nodejs.org/dist/$NODE_VERSION/node-$NODE_VERSION-linux-$NODE_ARCH.tar.xz" \
    "$NODE_SHA256" "$TOOLS_DIR/node" --strip-components=1
  local bin
  for bin in node npm npx; do link_bin "$TOOLS_DIR/node/bin/$bin" "$bin"; done

  install_archive "Go $GO_VERSION" \
    "https://go.dev/dl/go$GO_VERSION.linux-$GO_ARCH.tar.gz" \
    "$GO_SHA256" "$TOOLS_DIR/go" --strip-components=1
  for bin in go gofmt; do link_bin "$TOOLS_DIR/go/bin/$bin" "$bin"; done

  local ts_dir="$TOOLS_DIR/tree-sitter"
  if [[ -f "$ts_dir/.nvim-personal-sha256" && "$(cat "$ts_dir/.nvim-personal-sha256")" == "$TREE_SITTER_SHA256" ]]; then
    log "tree-sitter CLI $TREE_SITTER_VERSION already installed"
  else
    local gz="$WORK_DIR/tree-sitter.gz"
    download "https://github.com/tree-sitter/tree-sitter/releases/download/$TREE_SITTER_VERSION/tree-sitter-linux-$TS_ARCH.gz" \
      "$TREE_SITTER_SHA256" "$gz"
    mkdir -p "$ts_dir"
    gunzip -c "$gz" >"$ts_dir/tree-sitter.new"
    chmod 0755 "$ts_dir/tree-sitter.new"
    mv "$ts_dir/tree-sitter.new" "$ts_dir/tree-sitter"
    printf '%s\n' "$TREE_SITTER_SHA256" >"$ts_dir/.nvim-personal-sha256"
  fi
  link_bin "$ts_dir/tree-sitter" tree-sitter

  hash -r
  # tree-sitter release binaries print a harmless glibc "weak version" notice on
  # Debian 12 / Ubuntu 22.04; only the exit status matters.
  log "Runtimes: node $(node --version), $(go version | cut -d' ' -f3), $(tree-sitter --version 2>/dev/null)"
}

install_vivify() {
  if [[ "$SKIP_VIVIFY_INSTALL" == "true" ]]; then
    warn "Skipping Vivify install."
    return
  fi
  if [[ "$NVIM_ARCH" != "x86_64" ]]; then
    warn "Vivify only ships x86_64 Linux binaries; skipping. Markdown preview (<leader>mp) will not work."
    return
  fi

  local target="$TOOLS_DIR/vivify"
  install_archive "Vivify $VIVIFY_VERSION" \
    "https://github.com/jannis-baum/Vivify/releases/download/$VIVIFY_VERSION/vivify-linux.tar.gz" \
    "$VIVIFY_SHA256" "$target" --strip-components=1

  [[ -x "$target/viv" && -x "$target/vivify-server" ]] || die "Vivify archive did not contain viv and vivify-server."
  # viv is a shell script that looks for vivify-server next to itself or on PATH.
  link_bin "$target/viv" viv
  link_bin "$target/vivify-server" vivify-server
}

install_nerd_font() {
  if [[ "$SKIP_NERD_FONT_INSTALL" == "true" ]]; then
    warn "Skipping JetBrainsMono Nerd Font install."
    return
  fi

  install_archive "JetBrainsMono Nerd Font $NERD_FONTS_VERSION" \
    "https://github.com/ryanoasis/nerd-fonts/releases/download/$NERD_FONTS_VERSION/JetBrainsMono.tar.xz" \
    "$NERD_FONT_SHA256" "$FONT_DIR"

  if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f "$HOME/.local/share/fonts" >/dev/null || warn "fc-cache failed; refresh fonts manually."
  else
    warn "fc-cache not found (package fontconfig); refresh fonts manually."
  fi
}

# ---------------------------------------------------------------------------
# Language runtimes (Java, Python, Ruby)
# ---------------------------------------------------------------------------
#
# Mason needs Java >= 25 (jdtls), Python >= 3.11 (djlint) and Ruby >= 3.1
# (solargraph). Debian 12 packages Java 17 and Ubuntu 22.04 packages Python 3.10
# and Ruby 3.0. Where the system's runtime is too old, install_runtime installs
# the pinned upstream release as one transaction:
#
#   1. note which apt packages are installed;
#   2. download (sha256-checked) and unpack or build into
#      $TOOLS_DIR/<runtime>/<version>, next to any previous version;
#   3. validate it in place (it must run, have the expected version and do real
#      work: compile Java, create a venv with pip, load Ruby's native libraries);
#   4. only then point the links in ~/.local/bin at it, and check that PATH
#      resolves to them.
#
# If any step fails, the links are put back as they were, the new version's
# directory is removed and the apt packages the step added are purged, so the
# previous state (an older managed version, or the system runtime) stays in
# use. Build output goes to $LOG_DIR/runtime-<name>.log.
#
# Once a runtime is managed here it stays managed, so update mode moves it to
# a newly pinned version the same way.

# Print the path of CMD as found on PATH without ~/.local/bin, i.e. the
# system's own copy; fail if there is none.
system_cmd() {
  local parts=() dir
  IFS=: read -ra parts <<<"$PATH"
  for dir in "${parts[@]}"; do
    [[ -z "$dir" || "$dir" == "$LOCAL_BIN" ]] && continue
    if [[ -f "$dir/$1" && -x "$dir/$1" ]]; then
      printf '%s\n' "$dir/$1"
      return 0
    fi
  done
  return 1
}

java_major_of() {
  # `java -version` prints e.g. openjdk version "25.0.1" or "1.8.0_392" to stderr.
  "$1" -version 2>&1 | awk -F'"' '/version "/ {n = split($2, v, "."); print (v[1] == "1" ? v[2] : v[1]); exit}'
}
python_version_of() { "$1" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])' 2>/dev/null; }
ruby_version_of() { "$1" -e 'print RUBY_VERSION' 2>/dev/null; }

# True if a runtime is already managed here (some version passed validation).
runtime_managed() { compgen -G "$TOOLS_DIR/$1/*/.nvim-personal-ok" >/dev/null; }

dpkg_installed() {
  command -v dpkg-query >/dev/null 2>&1 || return 0
  dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 2>/dev/null | awk '$1 == "ii" {print $2}' | sort
}

# runtime_apt_install PKG...: build dependencies for a runtime. They are purged
# again by install_runtime's rollback if the runtime does not validate.
runtime_apt_install() {
  if [[ "$SKIP_APT" == "true" ]]; then
    warn "--skip-apt: not installing build dependencies ($*); the build may fail."
    return 0
  fi
  apt_get install -y --no-install-recommends "$@"
}

# install_runtime NAME LABEL DIR BUILD_FN VALIDATE_FN BIN...
# Install (or keep) the runtime in DIR and link DIR/bin/BIN into ~/.local/bin.
# Returns non-zero after rolling back if anything failed.
install_runtime() {
  local name="$1" label="$2" dir="$3" build="$4" validate="$5"
  shift 5
  local bins=("$@")
  local root stamp="$dir/.nvim-personal-ok" buildlog="$LOG_DIR/runtime-$name.log"
  local fresh="false" before="$WORK_DIR/dpkg-before-$name"
  root="$(dirname "$dir")"
  mkdir -p "$root"

  if [[ -f "$stamp" ]] && "$validate" "$dir" >>"$buildlog" 2>&1; then
    log "$label already installed ($dir)"
  else
    log "Installing $label into $dir (log: $buildlog)"
    dpkg_installed >"$before"
    rm -rf "$dir"
    fresh="true"
    if ! "$build" "$dir" >>"$buildlog" 2>&1; then
      runtime_rollback "$label" "$dir" "$before" "$buildlog" "build failed"
      return 1
    fi
    if ! "$validate" "$dir" >>"$buildlog" 2>&1; then
      runtime_rollback "$label" "$dir" "$before" "$buildlog" "validation failed"
      return 1
    fi
    printf '%s\n' "$label" >"$stamp"
  fi

  # Switch the links, remembering the old targets so they can be put back.
  local -A old_targets=()
  local bin
  for bin in "${bins[@]}"; do
    old_targets[$bin]="$(readlink "$LOCAL_BIN/$bin" 2>/dev/null || true)"
    link_bin "$dir/bin/$bin" "$bin"
  done
  hash -r

  local problem=""
  for bin in "${bins[@]}"; do
    if [[ "$(command -v "$bin")" != "$LOCAL_BIN/$bin" || ! -x "$LOCAL_BIN/$bin" ]]; then
      problem="$bin does not resolve to $LOCAL_BIN/$bin on PATH"
      break
    fi
  done
  if [[ -n "$problem" ]]; then
    for bin in "${bins[@]}"; do
      if [[ -n "${old_targets[$bin]}" ]]; then ln -sfn "${old_targets[$bin]}" "$LOCAL_BIN/$bin"; else rm -f "$LOCAL_BIN/$bin"; fi
    done
    hash -r
    if [[ "$fresh" == "true" ]]; then
      runtime_rollback "$label" "$dir" "$before" "$buildlog" "$problem"
    else
      warn "$label: $problem; previous links restored."
    fi
    return 1
  fi

  # The new version is live; drop any other versions.
  find "$root" -mindepth 1 -maxdepth 1 ! -path "$dir" -exec rm -rf {} +
  log "$label -> $LOCAL_BIN/${bins[0]}"
}

# runtime_rollback LABEL DIR DPKG_SNAPSHOT LOG REASON
runtime_rollback() {
  local label="$1" dir="$2" before="$3" logfile="$4" reason="$5"
  warn "$label: $reason; rolling back (log: $logfile)"
  rm -rf "$dir"
  rmdir "$(dirname "$dir")" 2>/dev/null || true # only if no other version is there
  if [[ -f "$before" && "$SKIP_APT" != "true" ]]; then
    local added=()
    mapfile -t added < <(comm -13 "$before" <(dpkg_installed))
    if ((${#added[@]} > 0)); then
      log "Removing the apt packages added for $label: ${added[*]}"
      apt_get purge -y "${added[@]}" || warn "Could not remove ${added[*]}; remove them manually if unwanted."
    fi
  fi
}

# Java: Eclipse Adoptium Temurin JDK (a prebuilt, relocatable tarball).
build_java() {
  local dir="$1" archive="$WORK_DIR/temurin.tar.gz"
  local major="${TEMURIN_VERSION%%.*}" tag="jdk-${TEMURIN_VERSION}" file_version="${TEMURIN_VERSION//+/_}"
  fetch_verified "https://github.com/adoptium/temurin${major}-binaries/releases/download/${tag//+/%2B}/OpenJDK${major}U-jdk_${TEMURIN_ARCH}_linux_hotspot_${file_version}.tar.gz" \
    "$TEMURIN_SHA256" "$archive" || return 1
  mkdir -p "$dir" || return 1
  tar -xzf "$archive" -C "$dir" --strip-components=1 || return 1
}

validate_java() {
  local dir="$1" major check="$WORK_DIR/java-check"
  major="$(java_major_of "$dir/bin/java")"
  echo "validate_java: $dir/bin/java reports major version ${major:-unknown}"
  [[ -n "$major" ]] && ((major >= JAVA_MIN_MAJOR)) || return 1
  # Compile and run a class: exercises javac, the JVM and the class library.
  rm -rf "$check" && mkdir -p "$check" || return 1
  printf 'public class Check { public static void main(String[] a) { System.out.println("java-ok"); } }\n' >"$check/Check.java"
  "$dir/bin/javac" -d "$check" "$check/Check.java" || return 1
  [[ "$("$dir/bin/java" -cp "$check" Check)" == "java-ok" ]]
}

ensure_java() {
  local system_java major=""
  system_java="$(system_cmd java || true)"
  [[ -n "$system_java" ]] && major="$(java_major_of "$system_java")"
  if ! runtime_managed java && [[ -n "$major" ]] && ((major >= JAVA_MIN_MAJOR)); then
    log "Java: system java $major ($system_java)"
    return
  fi

  if install_runtime java "Temurin JDK $TEMURIN_VERSION" "$TOOLS_DIR/java/jdk-$TEMURIN_VERSION" \
    build_java validate_java java javac jar jshell; then
    return
  fi

  fail_step "Could not install Java $JAVA_MIN_MAJOR (Temurin $TEMURIN_VERSION); rolled back. jdtls (Java LSP) will not start."
  if [[ -z "$system_java" && "$SKIP_APT" != "true" ]]; then
    local pkg
    for pkg in "${JDK_FALLBACK_CANDIDATES[@]}"; do
      if apt_has_candidate "$pkg"; then
        warn "Installing $pkg from apt so that at least an older java is available."
        apt_get install -y --no-install-recommends "$pkg" || warn "Installing $pkg failed."
        break
      fi
    done
  fi
}

# Python: built from the python.org source release with `make altinstall`, so it
# provides python3.X only and never replaces the system's python3. Mason looks
# for python3.11 ... python3.14 when python3 is too old for a package.
readonly PYTHON_MM="${PYTHON_VERSION%.*}"

build_python() {
  local dir="$1" archive="$WORK_DIR/Python-$PYTHON_VERSION.tar.xz" src="$WORK_DIR/python-src"
  runtime_apt_install "${PYTHON_BUILD_DEPS[@]}" || return 1
  fetch_verified "https://www.python.org/ftp/python/$PYTHON_VERSION/Python-$PYTHON_VERSION.tar.xz" \
    "$PYTHON_SHA256" "$archive" || return 1
  rm -rf "$src" && mkdir -p "$src" || return 1
  tar -xJf "$archive" -C "$src" --strip-components=1 || return 1
  (
    cd "$src" &&
      ./configure --prefix="$dir" --with-ensurepip=install &&
      make -j"$(nproc)" &&
      make altinstall
  ) || return 1
  rm -rf "$src"
}

validate_python() {
  local dir="$1" py="$1/bin/python$PYTHON_MM" venv="$WORK_DIR/python-check" version
  version="$(python_version_of "$py")"
  echo "validate_python: $py reports ${version:-nothing}"
  [[ -n "$version" ]] && version_at_least "$version" "$PYTHON_MIN" || return 1
  # Modules a source build silently omits when a -dev package is missing.
  "$py" -c 'import ssl, sqlite3, zlib, bz2, lzma, ctypes, readline, uuid, venv, ensurepip' || return 1
  # Mason installs every Python tool into a venv of its own, with pip.
  rm -rf "$venv"
  "$py" -m venv "$venv" || return 1
  "$venv/bin/python" -m pip --version || return 1
  rm -rf "$venv"
}

ensure_python() {
  if ! runtime_managed python; then
    local candidate path version
    for candidate in python3 python3.14 python3.13 python3.12 python3.11; do
      path="$(system_cmd "$candidate" || true)"
      [[ -n "$path" ]] || continue
      version="$(python_version_of "$path")"
      if [[ -n "$version" ]] && version_at_least "$version" "$PYTHON_MIN"; then
        log "Python: system $candidate $version ($path)"
        return
      fi
    done
  fi

  install_runtime python "Python $PYTHON_VERSION" "$TOOLS_DIR/python/$PYTHON_VERSION" \
    build_python validate_python "python$PYTHON_MM" "pip$PYTHON_MM" ||
    fail_step "Could not install Python $PYTHON_VERSION; rolled back. Mason falls back to older releases of tools that need Python $PYTHON_MIN (djlint)."
}

# Ruby: built from the ruby-lang.org source release. Its links shadow the
# system ruby and gem, which is what Mason uses to install solargraph.
build_ruby() {
  local dir="$1" archive="$WORK_DIR/ruby-$RUBY_VERSION.tar.gz" src="$WORK_DIR/ruby-src"
  runtime_apt_install "${RUBY_BUILD_DEPS[@]}" || return 1
  fetch_verified "https://cache.ruby-lang.org/pub/ruby/${RUBY_VERSION%.*}/ruby-$RUBY_VERSION.tar.gz" \
    "$RUBY_SHA256" "$archive" || return 1
  rm -rf "$src" && mkdir -p "$src" || return 1
  tar -xzf "$archive" -C "$src" --strip-components=1 || return 1
  (
    cd "$src" &&
      ./configure --prefix="$dir" --disable-install-doc &&
      make -j"$(nproc)" &&
      make install
  ) || return 1
  rm -rf "$src"
}

validate_ruby() {
  local dir="$1" version
  version="$(ruby_version_of "$dir/bin/ruby")"
  echo "validate_ruby: $dir/bin/ruby reports ${version:-nothing}"
  [[ -n "$version" ]] && version_at_least "$version" "$RUBY_MIN" || return 1
  # Native extensions a source build silently omits when a -dev package is
  # missing; gem installs need all three.
  "$dir/bin/ruby" -ropenssl -rpsych -rzlib -e 'puts "ruby-ok"' || return 1
  "$dir/bin/gem" --version || return 1
  local bin
  for bin in bundle irb erb rake; do [[ -x "$dir/bin/$bin" ]] || return 1; done
}

ensure_ruby() {
  if ! runtime_managed ruby; then
    local system_ruby version=""
    system_ruby="$(system_cmd ruby || true)"
    [[ -n "$system_ruby" ]] && version="$(ruby_version_of "$system_ruby")"
    if [[ -n "$version" ]] && version_at_least "$version" "$RUBY_MIN"; then
      log "Ruby: system ruby $version ($system_ruby)"
      return
    fi
  fi

  install_runtime ruby "Ruby $RUBY_VERSION" "$TOOLS_DIR/ruby/$RUBY_VERSION" \
    build_ruby validate_ruby ruby gem bundle irb erb rake ||
    fail_step "Could not install Ruby $RUBY_VERSION; rolled back. Mason falls back to an older solargraph that supports the system Ruby."
}

install_language_runtimes() {
  if [[ "$SKIP_RUNTIMES" == "true" ]]; then
    warn "Skipping Java, Python and Ruby checks. jdtls needs java >= $JAVA_MIN_MAJOR, djlint python >= $PYTHON_MIN, solargraph ruby >= $RUBY_MIN."
    return
  fi
  ensure_java
  ensure_python
  ensure_ruby
}

ensure_fd() {
  if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
    link_bin "$(command -v fdfind)" fd
    log "Linked fd -> fdfind"
  fi
}

setup_python_provider() {
  if [[ "$SKIP_PYTHON" == "true" ]]; then
    warn "Skipping Python provider venv."
    return
  fi

  log "Setting up the Neovim Python provider venv"
  if [[ -x "$NVIM_PYTHON_VENV/bin/python" ]] && ! "$NVIM_PYTHON_VENV/bin/python" -c 'import sys' 2>/dev/null; then
    warn "Existing provider venv is broken (Python was probably upgraded); recreating it."
    rm -rf "$NVIM_PYTHON_VENV"
  fi
  if [[ ! -x "$NVIM_PYTHON_VENV/bin/python" ]]; then
    mkdir -p "$(dirname "$NVIM_PYTHON_VENV")"
    python3 -m venv "$NVIM_PYTHON_VENV" || die "python3 -m venv failed (is python3-venv installed?)"
  fi

  local pip=("$NVIM_PYTHON_VENV/bin/python" -m pip install --quiet --disable-pip-version-check)
  [[ "$MODE" == "update" ]] && pip+=(--upgrade)
  "${pip[@]}" pynvim debugpy || fail_step "pip install pynvim debugpy failed."
}

# ---------------------------------------------------------------------------
# Shell startup files
# ---------------------------------------------------------------------------

readonly RC_BEGIN="# >>> nvim-personal bootstrap >>>"
readonly RC_END="# <<< nvim-personal bootstrap <<<"

write_rc_block() {
  local rc="$1"
  local tmp="$WORK_DIR/rc.$$"
  touch "$rc"
  # Drop any previous copy of the block, then append the current one.
  awk -v b="$RC_BEGIN" -v e="$RC_END" '$0==b {skip=1; next} $0==e {skip=0; next} !skip' "$rc" >"$tmp"
  cat >>"$tmp" <<EOF
$RC_BEGIN
# Managed by nvim-personal bootstrap.sh; changes inside this block are overwritten.
# Neovim, Node.js, Go, tree-sitter, Vivify and, where the distro's are too old,
# Java, Python 3.x and Ruby are linked into ~/.local/bin.
case ":\$PATH:" in
  *":\$HOME/.local/bin:"*) ;;
  *) export PATH="\$HOME/.local/bin:\$PATH" ;;
esac
$RC_END
EOF
  if ! cmp -s "$tmp" "$rc"; then
    cat "$tmp" >"$rc"
    log "Updated PATH block in $rc"
  fi
}

ensure_shell_rc() {
  local login
  login="$(basename "$(getent passwd "$(id -un)" | cut -d: -f7)")"
  write_rc_block "$HOME/.bashrc"
  if [[ -f "$HOME/.zshrc" || "$(basename "${SHELL:-}")" == "zsh" || "$login" == "zsh" ]]; then
    write_rc_block "$HOME/.zshrc"
  fi
  if [[ -d "$HOME/.config/fish" || "$login" == "fish" ]]; then
    local fish_conf="$HOME/.config/fish/conf.d/nvim-personal.fish" tmp="$WORK_DIR/fish.$$"
    mkdir -p "$(dirname "$fish_conf")"
    # shellcheck disable=SC2016 # fish syntax, written literally
    printf '%s\n' "# Managed by nvim-personal bootstrap.sh; overwritten on every run." \
      'contains -- $HOME/.local/bin $PATH; or set -gx PATH $HOME/.local/bin $PATH' >"$tmp"
    if ! cmp -s "$tmp" "$fish_conf"; then
      mv "$tmp" "$fish_conf"
      log "Updated PATH in $fish_conf"
    fi
  fi
}

# ---------------------------------------------------------------------------
# Personal settings: terminal font, login shell, leader key, colorscheme,
# hotkeys
# ---------------------------------------------------------------------------
#
# A new machine gets the defaults at the top of this file (the DEFAULT_*
# settings). On a machine that already has its own choices, a run never
# silently discards them:
#
#   - interactive: for each setting that differs from the default, ask whether
#     to keep it or go back to the default;
#   - --yes: keep it, and list it in the summary;
#   - --customize: walk through every setting instead, showing the current
#     value and the default, and apply what is chosen.
#
# The Neovim side lives in ~/.config/nvim/lua/custom/ (gitignored, carried over
# by install_config), see lua/nvim-personal/custom.lua. What this script set,
# and the terminal font a machine had before, is recorded in $SETTINGS_RECORD.
# The terminal font is only applied by default on the first deployment to a
# machine (no record yet); after that a different font is a customization.

SETTINGS_SUMMARY=() # lines for print_summary
KEPT_CUSTOM=()      # customizations kept although they differ from the defaults
TERMINALS=()

record_get() {
  [[ -f "$SETTINGS_RECORD" ]] || return 1
  awk -v k="$1" 'index($0, k "=") == 1 {print substr($0, length(k) + 2); found = 1; exit} END {exit !found}' "$SETTINGS_RECORD"
}

record_set() {
  mkdir -p "$(dirname "$SETTINGS_RECORD")"
  local tmp="$SETTINGS_RECORD.tmp"
  {
    [[ -f "$SETTINGS_RECORD" ]] && awk -v k="$1" 'index($0, k "=") != 1' "$SETTINGS_RECORD"
    printf '%s=%s\n' "$1" "$2"
  } >"$tmp"
  mv "$tmp" "$SETTINGS_RECORD"
}

# keep_customization LABEL CURRENT DEFAULT: true to keep CURRENT. Asks when
# interactive; --yes keeps it.
keep_customization() {
  local label="$1" current="$2" default="$3"
  if confirm "$label is '$current' (the default is '$default'). Keep yours?" "y"; then
    KEPT_CUSTOM+=("$label: $current (default: $default)")
    return 0
  fi
  return 1
}

# Interactive helpers for --customize. Input comes from stdin (a terminal).
REPLY_VALUE=""
ask() {
  local prompt="$1" default="${2:-}" answer=""
  if ! read -r -p "$prompt${default:+ [$default]} " answer; then
    [[ -n "$default" || -n "$answer" ]] || die "No answer (input ended)."
  fi
  REPLY_VALUE="${answer:-$default}"
}

# menu_choose PROMPT: numbered menu of MENU_LABELS; option 1 is the default
# (Enter). Sets CHOICE_KEY to the matching entry of MENU_KEYS.
MENU_LABELS=() MENU_KEYS=() CHOICE_KEY=""
menu_add() {
  MENU_KEYS+=("$1")
  MENU_LABELS+=("$2")
}
menu_choose() {
  choose "$1" "${MENU_LABELS[@]}"
  CHOICE_KEY="${MENU_KEYS[CHOICE - 1]}"
  MENU_LABELS=() MENU_KEYS=()
}

# choose PROMPT OPTION...: numbered menu; option 1 is the default (Enter).
# Sets CHOICE to the chosen number.
CHOICE=0
choose() {
  local prompt="$1"
  shift
  local i
  for ((i = 1; i <= $#; i++)); do
    printf '  %d) %s\n' "$i" "${!i}" >&2
  done
  while true; do
    ask "$prompt" "1"
    if [[ "$REPLY_VALUE" =~ ^[0-9]+$ ]] && ((REPLY_VALUE >= 1 && REPLY_VALUE <= $#)); then
      CHOICE="$REPLY_VALUE"
      return
    fi
    printf '  Please enter a number from 1 to %d.\n' "$#" >&2
  done
}

customize_heading() { printf '\n== %s\n' "$*" >&2; }

# --- Terminal font -----------------------------------------------------------
# GNOME Terminal keeps the font per profile (the default profile is set);
# Ptyxis, the terminal of Ubuntu 25.10 and later, has one font for all profiles.

FONT_NOTE="" # why no terminal font was set, for the summary

# True when gsettings can reach this user's desktop session (also from an SSH
# login into a machine where the user is logged in on the desktop).
desktop_session() {
  command -v gsettings >/dev/null 2>&1 || return 1
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    local bus="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus"
    [[ -S "$bus" ]] || return 1
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$bus"
  fi
  command -v gdbus >/dev/null 2>&1 || return 0
  gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.GetId >/dev/null 2>&1
}

detect_terminals() {
  TERMINALS=()
  local schemas
  schemas="$(gsettings list-schemas 2>/dev/null || true)"
  grep -qx 'org.gnome.Terminal.ProfilesList' <<<"$schemas" && TERMINALS+=(gnome-terminal)
  grep -qx 'org.gnome.Ptyxis' <<<"$schemas" && TERMINALS+=(ptyxis)
  return 0
}

terminal_label() {
  case "$1" in
    gnome-terminal) echo "GNOME Terminal font" ;;
    ptyxis) echo "Ptyxis font" ;;
  esac
}

unquote() {
  local v="$1"
  v="${v#\'}"
  printf '%s\n' "${v%\'}"
}

# terminal_schema TERM: sets SCHEMA and FONT_KEY for TERM.
SCHEMA="" FONT_KEY=""
terminal_schema() {
  case "$1" in
    gnome-terminal)
      local uuid
      uuid="$(unquote "$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null)")"
      [[ -n "$uuid" ]] || return 1
      SCHEMA="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:$uuid/"
      FONT_KEY="font"
      ;;
    ptyxis) SCHEMA="org.gnome.Ptyxis" FONT_KEY="font-name" ;;
    *) return 1 ;;
  esac
}

# terminal_font TERM: the font TERM uses, e.g. "Monospace 12" or
# "system font (Ubuntu Sans Mono 13)".
terminal_font() {
  terminal_schema "$1" || return 1
  if [[ "$(gsettings get "$SCHEMA" use-system-font 2>/dev/null)" == "true" ]]; then
    local sys
    sys="$(gsettings get org.gnome.desktop.interface monospace-font-name 2>/dev/null || echo "'unknown'")"
    printf 'system font (%s)\n' "$(unquote "$sys")"
  else
    unquote "$(gsettings get "$SCHEMA" "$FONT_KEY" 2>/dev/null)"
  fi
}

set_terminal_font() {
  local term="$1" font="$2"
  terminal_schema "$term" || return 1
  gsettings set "$SCHEMA" "$FONT_KEY" "$font" &&
    gsettings set "$SCHEMA" use-system-font false &&
    [[ "$(terminal_font "$term")" == "$font" ]]
}

font_family() { sed -E 's/ [0-9]+(\.[0-9]+)?$//' <<<"$1"; }
font_size() { grep -oE '[0-9]+(\.[0-9]+)?$' <<<"$1" || true; }

font_installed() {
  local family
  family="$(font_family "$1")"
  fc-list : family 2>/dev/null | tr ',' '\n' | grep -qixF -- "$family"
}

# apply_terminal_font TERM FONT CURRENT: schedule FONT for TERM, remembering
# the font the machine had before nvim-personal first changed it. The font is
# set by apply_pending_fonts at the very end of the run.
PENDING_FONTS=() # "TERM|FONT|CURRENT"
apply_terminal_font() {
  local term="$1" font="$2" current="$3" label
  label="$(terminal_label "$term")"
  if ! font_installed "$font"; then
    fail_step "$label: '$(font_family "$font")' is not installed; left at '$current'."
    return 1
  fi
  record_get "font.$term.previous" >/dev/null || record_set "font.$term.previous" "$current"
  PENDING_FONTS+=("$term|$font|$current")
  SETTINGS_SUMMARY+=("$label: set to $font (was: $current)")
}

# A font change repaints every open window of that terminal at once, and a
# terminal that was started before the font was installed can then draw only
# boxes until it is reopened. So the fonts are set last, after the summary,
# with a note the user can still read.
apply_pending_fonts() {
  ((${#PENDING_FONTS[@]} > 0)) || return 0
  local entry term font current label
  printf '\nSetting the terminal font now. If the text in this window turns into boxes,\nclose the window and open a new one: the new font then shows correctly.\n' >&2
  for entry in "${PENDING_FONTS[@]}"; do
    IFS='|' read -r term font current <<<"$entry"
    label="$(terminal_label "$term")"
    if set_terminal_font "$term" "$font"; then
      record_set "font.$term" "$font"
      log "$label: $font (was: $current)"
    else
      fail_step "$label: could not set '$font'; it is still '$current'."
    fi
  done
}

# Returns non-zero (with FONT_NOTE set) when no terminal can be configured.
terminal_fonts_available() {
  if ! desktop_session; then
    FONT_NOTE="no desktop session here (e.g. over SSH or in a container)"
    return 1
  fi
  detect_terminals
  if ((${#TERMINALS[@]} == 0)); then
    FONT_NOTE="neither GNOME Terminal nor Ptyxis is installed"
    return 1
  fi
}

reconcile_terminal_font() {
  terminal_fonts_available || return 0
  local term current label
  for term in "${TERMINALS[@]}"; do
    label="$(terminal_label "$term")"
    current="$(terminal_font "$term")" || {
      warn "$label: could not read the current font; leaving it alone."
      continue
    }
    if [[ "$current" == "$DEFAULT_TERMINAL_FONT" ]]; then
      record_set "font.$term" "$current"
      SETTINGS_SUMMARY+=("$label: $current (default)")
    elif ! record_get "font.$term" >/dev/null; then
      # First deployment to this machine: set the default.
      apply_terminal_font "$term" "$DEFAULT_TERMINAL_FONT" "$current" || true
    elif ! keep_customization "$label" "$current" "$DEFAULT_TERMINAL_FONT"; then
      apply_terminal_font "$term" "$DEFAULT_TERMINAL_FONT" "$current" || true
    fi
  done
}

customize_terminal_font() {
  customize_heading "Terminal font"
  if ! terminal_fonts_available; then
    printf '  Not set here: %s.\n  Select "%s" in your terminal'"'"'s preferences\n  (when you connect over SSH: on the machine you connect from).\n' \
      "$FONT_NOTE" "$DEFAULT_TERMINAL_FONT" >&2
    return 0
  fi
  local term current label previous size family
  for term in "${TERMINALS[@]}"; do
    label="$(terminal_label "$term")"
    current="$(terminal_font "$term")" || continue
    previous="$(record_get "font.$term.previous" || true)"
    printf '%s: %s (default: %s)\n' "$label" "$current" "$DEFAULT_TERMINAL_FONT" >&2
    if [[ "$current" == "$DEFAULT_TERMINAL_FONT" ]]; then
      menu_add keep "Keep $current (default)"
    else
      menu_add keep "Keep $current"
      menu_add default "Default: $DEFAULT_TERMINAL_FONT"
    fi
    menu_add size "$(font_family "$DEFAULT_TERMINAL_FONT") in another size"
    menu_add other "Another installed font"
    [[ -n "$previous" && "$previous" != "$current" && "$previous" != system\ font* ]] &&
      menu_add previous "The font before nvim-personal: $previous"
    menu_choose "Choose [1-${#MENU_KEYS[@]}]:"
    case "$CHOICE_KEY" in
      keep) record_set "font.$term" "$current" ;;
      default) apply_terminal_font "$term" "$DEFAULT_TERMINAL_FONT" "$current" || true ;;
      size)
        while true; do
          ask "  Size:" "$(font_size "$DEFAULT_TERMINAL_FONT")"
          [[ "$REPLY_VALUE" =~ ^[0-9]{1,2}(\.[0-9])?$ ]] && break
          printf '  Please enter a size such as 11 or 12.5.\n' >&2
        done
        apply_terminal_font "$term" "$(font_family "$DEFAULT_TERMINAL_FONT") $REPLY_VALUE" "$current" || true
        ;;
      other)
        printf '  Installed monospace fonts:\n' >&2
        fc-list :spacing=mono family 2>/dev/null | cut -d, -f1 | sort -u | sed 's/^/    /' >&2
        while true; do
          ask "  Font name (as listed above):" ""
          family="$REPLY_VALUE"
          [[ -n "$family" ]] && font_installed "$family" && break
          printf '  "%s" is not installed; pick one from the list.\n' "$family" >&2
        done
        size="$(font_size "$current")"
        ask "  Size:" "${size:-$(font_size "$DEFAULT_TERMINAL_FONT")}"
        apply_terminal_font "$term" "$family $REPLY_VALUE" "$current" || true
        ;;
      previous) apply_terminal_font "$term" "$previous" "$current" || true ;;
    esac
  done
}

# --- Login shell -------------------------------------------------------------

login_shell() { getent passwd "$(id -un)" | cut -d: -f7; }

# set_login_shell NAME: install NAME if needed and make it the login shell.
set_login_shell() {
  local name="$1" path=""
  if ! command -v "$name" >/dev/null 2>&1; then
    if [[ "$SKIP_APT" == "true" ]]; then
      fail_step "Login shell: $name is not installed (and --skip-apt was given)."
      return 1
    fi
    apt_get install -y --no-install-recommends "$name" || {
      fail_step "Login shell: could not install $name."
      return 1
    }
  fi
  # chsh only accepts shells listed in /etc/shells.
  path="$(awk -v n="/$name" 'substr($0, length($0) - length(n) + 1) == n' /etc/shells | while read -r p; do
    [[ -x "$p" ]] && echo "$p" && break
  done)"
  [[ -n "$path" ]] || path="$(command -v "$name")"
  if [[ "$EUID" -eq 0 ]]; then
    chsh -s "$path" "$(id -un)"
  elif ((${#SUDO[@]} > 0)); then
    "${SUDO[@]}" chsh -s "$path" "$(id -un)"
  else
    log "chsh asks for your password."
    chsh -s "$path"
  fi || true
  if [[ "$(login_shell)" != "$path" ]]; then
    fail_step "Login shell: could not change it to $path."
    return 1
  fi
  SETTINGS_SUMMARY+=("Login shell: $name ($path; takes effect at your next login)")
  log "Login shell: $path (takes effect at your next login)"
  ensure_shell_rc
}

reconcile_login_shell() {
  local current name
  current="$(login_shell)"
  name="${current##*/}"
  [[ -n "$current" ]] || return 0
  if [[ "$name" == "$DEFAULT_LOGIN_SHELL" ]]; then
    SETTINGS_SUMMARY+=("Login shell: $name (default)")
  elif ! keep_customization "Login shell" "$name" "$DEFAULT_LOGIN_SHELL"; then
    set_login_shell "$DEFAULT_LOGIN_SHELL" || true
  fi
}

customize_login_shell() {
  customize_heading "Login shell"
  local current name options=() choices=() s
  current="$(login_shell)"
  name="${current##*/}"
  printf 'Login shell: %s (default: %s)\n' "$name" "$DEFAULT_LOGIN_SHELL" >&2
  options=("Keep $name")
  for s in bash zsh fish; do
    [[ "$s" == "$name" ]] && continue
    choices+=("$s")
    if [[ "$s" == "$DEFAULT_LOGIN_SHELL" ]]; then options+=("$s (default)"); else options+=("$s"); fi
  done
  choose "Choose [1-${#options[@]}]:" "${options[@]}"
  ((CHOICE == 1)) && return 0
  set_login_shell "${choices[CHOICE - 2]}" || true
}

# --- Neovim: leader key, colorscheme, hotkeys (lua/custom/) -----------------

readonly LEADER_TAG="-- nvim-personal:leader"
readonly COLORSCHEME_TAG="-- nvim-personal:colorscheme"

leader_label() {
  case "$1" in
    " ") echo "Space" ;;
    *) echo "$1" ;;
  esac
}

# The leader key set in lua/custom/options.lua, or the default.
custom_leader() {
  local code
  code="$(grep -F -- "$LEADER_TAG" "$CUSTOM_DIR/options.lua" 2>/dev/null | sed -nE 's/.*nr2char\(([0-9]+)\).*/\1/p' | head -n1)"
  if [[ -z "$code" ]]; then
    printf '%s\n' "$DEFAULT_LEADER"
  else
    # shellcheck disable=SC2059 # the format is the escape for the character code
    printf "\\x$(printf '%x' "$code")\n"
  fi
}

custom_colorscheme() {
  local name
  name="$(grep -F -- "$COLORSCHEME_TAG" "$CUSTOM_DIR/colorscheme.lua" 2>/dev/null | grep -oE "colorscheme '[A-Za-z0-9_.-]+'" | head -n1 | cut -d"'" -f2)"
  printf '%s\n' "${name:-$DEFAULT_COLORSCHEME}"
}

keymaps_template() {
  cat <<'EOF'
-- Personal hotkeys, kept across ./update.sh and ./bootstrap.sh runs.
--
-- Each entry is { mode, lhs, rhs, opts }, as for vim.keymap.set, or
-- { mode, lhs, false } to remove a default mapping. They are applied after the
-- defaults (and again whenever a plugin loads), so they win. The defaults are
-- in the README's Hotkeys section; in Neovim, :map lists every mapping.
--
-- Examples (remove the leading "--" to use one):
--
--   { 'n', '<leader>w', '<cmd>write<CR>', { desc = 'Save file' } },
--   { 'n', '<C-d>', false },  -- <C-d> scrolls down again (the default maps it to LSP definition)
--   { 'n', 'gd', vim.lsp.buf.definition, { desc = 'LSP go to definition' } },

return {
}
EOF
}

# True if lua/custom/keymaps.lua holds hotkeys (anything but the template).
custom_keymaps_in_use() {
  [[ -f "$CUSTOM_DIR/keymaps.lua" ]] && ! cmp -s <(keymaps_template) "$CUSTOM_DIR/keymaps.lua"
}

# Copy FILE to a dated backup before it is changed or removed.
backup_custom_file() {
  local dir
  dir="$STATE_ROOT/backups/custom-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$dir"
  cp -a "$1" "$dir/"
  log "Saved a copy of $1 in $dir"
}

# write_leader CHAR: set the leader in lua/custom/options.lua (the default
# removes the setting again).
write_leader() {
  local ch="$1" file="$CUSTOM_DIR/options.lua" tmp code
  mkdir -p "$CUSTOM_DIR"
  [[ -f "$file" ]] && backup_custom_file "$file"
  tmp="$(mktemp)"
  if [[ -f "$file" ]]; then
    grep -vF -- "$LEADER_TAG" "$file" >"$tmp" || true
  else
    printf '%s\n' "-- Personal options, loaded before plugins; kept across updates." >"$tmp"
  fi
  if [[ "$ch" != "$DEFAULT_LEADER" ]]; then
    code="$(printf '%d' "'$ch")"
    printf 'vim.g.mapleader = vim.fn.nr2char(%d) %s\nvim.g.maplocalleader = vim.fn.nr2char(%d) %s\n' \
      "$code" "$LEADER_TAG" "$code" "$LEADER_TAG" >>"$tmp"
  fi
  if grep -qvE '^\s*(--.*)?$' "$tmp"; then
    mv "$tmp" "$file"
  else
    rm -f "$tmp" "$file"
  fi
  SETTINGS_SUMMARY+=("Leader key: $(leader_label "$ch")")
  log "Leader key: $(leader_label "$ch") ($file)"
}

write_colorscheme() {
  local name="$1" file="$CUSTOM_DIR/colorscheme.lua"
  [[ -f "$file" ]] && backup_custom_file "$file"
  if [[ "$name" == "$DEFAULT_COLORSCHEME" ]]; then
    rm -f "$file"
  else
    mkdir -p "$CUSTOM_DIR"
    printf '%s\nvim.cmd.colorscheme '"'"'%s'"'"' %s\n' \
      "-- Personal colorscheme, loaded after plugins; kept across updates." "$name" "$COLORSCHEME_TAG" >"$file"
  fi
  SETTINGS_SUMMARY+=("Colorscheme: $name")
  log "Colorscheme: $name"
}

reset_keymaps() {
  backup_custom_file "$CUSTOM_DIR/keymaps.lua"
  rm -f "$CUSTOM_DIR/keymaps.lua"
  SETTINGS_SUMMARY+=("Hotkeys: back to the defaults")
}

# nvim_eval LUA: run LUA headlessly with the config loaded; prints what it
# writes with io.stdout:write. Fails if it calls cquit.
nvim_eval() {
  NVIM_PERSONAL_BOOTSTRAP=1 nvim --headless -c "lua $1" -c "qall!" 2>/dev/null
}

keymaps_problem() {
  nvim_eval "local _, e = require('nvim-personal.custom').read_keymaps(); if e then io.stdout:write(e) end"
}

reconcile_neovim_overrides() {
  local leader scheme
  leader="$(custom_leader)"
  if [[ "$leader" != "$DEFAULT_LEADER" ]] &&
    ! keep_customization "Leader key" "$(leader_label "$leader")" "$(leader_label "$DEFAULT_LEADER")"; then
    write_leader "$DEFAULT_LEADER"
  fi
  scheme="$(custom_colorscheme)"
  if [[ "$scheme" != "$DEFAULT_COLORSCHEME" ]] &&
    ! keep_customization "Colorscheme" "$scheme" "$DEFAULT_COLORSCHEME"; then
    write_colorscheme "$DEFAULT_COLORSCHEME"
  fi
  if custom_keymaps_in_use &&
    ! keep_customization "Hotkeys" "your lua/custom/keymaps.lua" "the built-in set"; then
    reset_keymaps
  fi
}

customize_leader() {
  customize_heading "Leader key"
  local current
  current="$(custom_leader)"
  printf 'Leader key: %s (default: %s). Hotkeys such as <leader>f (format) and <leader>mp (preview) start with it.\n' \
    "$(leader_label "$current")" "$(leader_label "$DEFAULT_LEADER")" >&2
  local key label
  if [[ "$current" == "$DEFAULT_LEADER" ]]; then
    menu_add keep "Keep $(leader_label "$current") (default)"
  else
    menu_add keep "Keep $(leader_label "$current")"
  fi
  for key in " " "," "\\"; do
    [[ "$key" == "$current" ]] && continue
    case "$key" in
      " ") label="Space" ;;
      ",") label=", (comma)" ;;
      *) label="\\ (backslash)" ;;
    esac
    [[ "$key" == "$DEFAULT_LEADER" ]] && label+=" (default)"
    menu_add "$key" "$label"
  done
  menu_add other "Another key"
  menu_choose "Choose [1-${#MENU_KEYS[@]}]:"
  case "$CHOICE_KEY" in
    keep) return 0 ;;
    other)
      while true; do
        ask "  Key (one character):" ""
        [[ ${#REPLY_VALUE} -eq 1 && "$REPLY_VALUE" =~ [[:graph:]] ]] && break
        printf '  Please type exactly one visible character.\n' >&2
      done
      write_leader "$REPLY_VALUE"
      ;;
    *) write_leader "$CHOICE_KEY" ;;
  esac
}

customize_colorscheme() {
  customize_heading "Colorscheme"
  local current available=() name
  current="$(custom_colorscheme)"
  read -ra available <<<"$(nvim_eval "io.stdout:write(table.concat(vim.fn.getcompletion('', 'color'), ' '))" || true)"
  printf 'Colorscheme: %s (default: %s)\n' "$current" "$DEFAULT_COLORSCHEME" >&2
  if ((${#available[@]} > 0)); then
    printf '  Available: %s\n' "${available[*]}" | fold -s -w 78 >&2
  fi
  if [[ "$current" == "$DEFAULT_COLORSCHEME" ]]; then
    menu_add keep "Keep $current (default)"
  else
    menu_add keep "Keep $current"
    menu_add default "$DEFAULT_COLORSCHEME (default)"
  fi
  menu_add other "Another one (type its name)"
  menu_choose "Choose [1-${#MENU_KEYS[@]}]:"
  case "$CHOICE_KEY" in
    keep) return 0 ;;
    default) write_colorscheme "$DEFAULT_COLORSCHEME" ;;
    other)
      while true; do
        ask "  Name:" ""
        name="$REPLY_VALUE"
        if [[ "$name" =~ ^[A-Za-z0-9_.-]+$ ]] &&
          nvim_eval "if not pcall(vim.cmd.colorscheme, '$name') then vim.cmd.cquit() end" >/dev/null; then
          break
        fi
        printf '  "%s" is not an installed colorscheme.\n' "$name" >&2
      done
      write_colorscheme "$name"
      ;;
  esac
}

customize_keymaps() {
  customize_heading "Hotkeys"
  local file="$CUSTOM_DIR/keymaps.lua" options problem
  if custom_keymaps_in_use; then
    printf 'Hotkeys: the defaults plus your changes in %s\n' "$file" >&2
    options=("Keep them" "Edit $file now" "Back to the defaults (a copy is saved)")
  else
    printf 'Hotkeys: the defaults (listed in the README'"'"'s Hotkeys section; :map in Neovim).\n' >&2
    printf 'Your own go in %s, which keeps them across updates.\n' "$file" >&2
    options=("Keep the defaults" "Add or change hotkeys now (opens $file in Neovim, with examples)")
  fi
  choose "Choose [1-${#options[@]}]:" "${options[@]}"
  case "$CHOICE" in
    1) return 0 ;;
    3)
      reset_keymaps
      return 0
      ;;
  esac
  mkdir -p "$CUSTOM_DIR"
  if [[ -f "$file" ]]; then backup_custom_file "$file"; else keymaps_template >"$file"; fi
  while true; do
    # NVIM_PERSONAL_BOOTSTRAP=1 keeps Mason and treesitter from installing on
    # start; their messages would otherwise interrupt the edit with a pager.
    NVIM_PERSONAL_BOOTSTRAP=1 nvim "$file" </dev/tty >/dev/tty 2>&1 || true
    problem="$(keymaps_problem || true)"
    [[ -z "$problem" ]] && break
    printf '  %s has a problem: %s\n' "$file" "$problem" >&2
    if ! confirm "  Edit it again? (No restores the defaults)" "y"; then
      reset_keymaps
      return 0
    fi
  done
  if custom_keymaps_in_use; then
    SETTINGS_SUMMARY+=("Hotkeys: defaults plus $file")
  else
    rm -f "$file"
  fi
}

customize_settings() {
  if [[ ! -t 0 ]]; then
    fail_step "--customize needs an interactive terminal; nothing was customized."
    return
  fi
  cat >&2 <<EOF

------------------------------------------------------------------------
Customize: each setting shows its current value and the default.
Press Enter to keep the current value.
EOF
  customize_terminal_font
  customize_login_shell
  if command -v nvim >/dev/null 2>&1 && [[ -f "$NVIM_CONFIG_DIR/init.lua" ]]; then
    customize_leader
    customize_colorscheme
    customize_keymaps
  else
    warn "Neovim or its config is missing; skipping the leader key, colorscheme and hotkeys."
  fi
}

configure_personal_settings() {
  if [[ "$CUSTOMIZE" == "true" ]]; then
    customize_settings
  else
    reconcile_terminal_font
    reconcile_login_shell
    reconcile_neovim_overrides
  fi
}

# ---------------------------------------------------------------------------
# Config source and install
# ---------------------------------------------------------------------------

CONFIG_SOURCE=""

choose_repo_mode() {
  [[ -n "$REPO_MODE" ]] && return
  if [[ "$ASSUME_YES" == "true" ]]; then
    REPO_MODE="https"
    return
  fi
  if ssh -o BatchMode=yes -o ConnectTimeout=5 -T git@github.com 2>&1 | grep -qi "successfully authenticated"; then
    if confirm "GitHub SSH authentication works. Clone with SSH?" "y"; then REPO_MODE="ssh"; else REPO_MODE="https"; fi
  else
    REPO_MODE="https"
  fi
}

resolve_config_source() {
  if is_config_checkout "$SCRIPT_DIR"; then
    CONFIG_SOURCE="$SCRIPT_DIR"
    log "Using the local checkout at $CONFIG_SOURCE (including uncommitted changes)"
    return
  fi

  choose_repo_mode
  local url="$HTTPS_REPO"
  [[ "$REPO_MODE" == "ssh" ]] && url="$SSH_REPO"
  log "Script is not inside a checkout; cloning $url"
  git clone --quiet "$url" "$WORK_DIR/nvim-personal" || die "git clone failed."
  CONFIG_SOURCE="$WORK_DIR/nvim-personal"
}

choose_existing_mode() {
  [[ -n "$EXISTING_MODE" ]] && return
  if [[ "$ASSUME_YES" == "true" ]]; then
    EXISTING_MODE="backup-replace"
    return
  fi

  cat >&2 <<EOF

$NVIM_CONFIG_DIR already exists and differs from $CONFIG_SOURCE.

  1) backup-replace    move it to a timestamped backup, install a fresh copy
  2) upgrade-in-place  back it up, then rsync the new files over it
  3) skip              leave it alone

EOF
  local choice
  while true; do
    read -r -p "Select [1/2/3]: " choice
    case "$choice" in
      1) EXISTING_MODE="backup-replace" && break ;;
      2) EXISTING_MODE="upgrade-in-place" && break ;;
      3) EXISTING_MODE="skip" && break ;;
      *) warn "Please choose 1, 2, or 3." ;;
    esac
  done
}

# copy_config SRC DEST: install a fresh copy of the config. lua/custom/ holds a
# machine's personal overrides, so the source's own copy (if any) is not taken.
copy_config() {
  cp -a "$1" "$2"
  rm -rf "$2/lua/custom"
}

# keep_custom_dir BACKUP: bring the personal overrides back from BACKUP.
keep_custom_dir() {
  if [[ -d "$1/lua/custom" ]]; then
    cp -a "$1/lua/custom" "$NVIM_CONFIG_DIR/lua/custom"
    log "Kept your personal overrides (lua/custom/)"
  fi
}

install_config() {
  resolve_config_source

  if same_path "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR"; then
    log "Running from $NVIM_CONFIG_DIR itself; the config is already in place."
    return
  fi

  mkdir -p "$(dirname "$NVIM_CONFIG_DIR")"

  if [[ ! -e "$NVIM_CONFIG_DIR" && ! -L "$NVIM_CONFIG_DIR" ]]; then
    log "Installing config to $NVIM_CONFIG_DIR"
    copy_config "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR"
    return
  fi

  # lua/custom/ (personal overrides) is not part of the comparison.
  if diff -rq --exclude=.git --exclude=custom "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR" >/dev/null 2>&1; then
    log "$NVIM_CONFIG_DIR already matches $CONFIG_SOURCE"
    return
  fi

  choose_existing_mode
  local backup
  backup="$NVIM_CONFIG_DIR.backup.$(date +%Y%m%d-%H%M%S)"
  case "$EXISTING_MODE" in
    skip)
      warn "Leaving $NVIM_CONFIG_DIR unchanged; the remaining steps use it as-is."
      ;;
    backup-replace)
      log "Moving existing config to $backup"
      mv "$NVIM_CONFIG_DIR" "$backup"
      copy_config "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR"
      keep_custom_dir "$backup"
      log "Installed config to $NVIM_CONFIG_DIR"
      ;;
    upgrade-in-place)
      log "Backing up existing config to $backup"
      cp -a "$NVIM_CONFIG_DIR" "$backup"
      rsync -a --delete --exclude .git --exclude /lua/custom/ "$CONFIG_SOURCE/" "$NVIM_CONFIG_DIR/"
      log "Updated $NVIM_CONFIG_DIR in place"
      ;;
  esac
}

# Update mode rewrites lazy-lock.json (Lazy sync). Left uncommitted, that copy
# blocks the next `git pull --ff-only` whenever the lockfile also changed
# upstream, and would make --restore-lock restore the just-updated versions.
# Keep it in the log directory and go back to the committed lockfile.
reset_local_lockfile() {
  [[ -d "$NVIM_CONFIG_DIR/.git" ]] || return 0
  git -C "$NVIM_CONFIG_DIR" ls-files --error-unmatch lazy-lock.json >/dev/null 2>&1 || return 0
  git -C "$NVIM_CONFIG_DIR" diff --quiet -- lazy-lock.json && return 0
  cp "$NVIM_CONFIG_DIR/lazy-lock.json" "$LOG_DIR/lazy-lock.local.json"
  git -C "$NVIM_CONFIG_DIR" checkout -- lazy-lock.json
  log "lazy-lock.json had uncommitted changes (from an earlier update); saved them to $LOG_DIR/lazy-lock.local.json and reset it to the committed version."
}

# Update mode: pull ~/.config/nvim, then make sure the rest of the run uses that
# config's own bootstrap.sh, so its pins and steps are the ones applied.
update_config_repo() {
  local before="" after=""

  if [[ "$SKIP_REPO" == "true" ]]; then
    warn "Skipping git pull."
    [[ "$RESTORE_LOCK" == "true" ]] && reset_local_lockfile
  elif [[ ! -d "$NVIM_CONFIG_DIR/.git" ]]; then
    warn "$NVIM_CONFIG_DIR is not a git checkout; skipping git pull."
  else
    reset_local_lockfile
    git -C "$NVIM_CONFIG_DIR" status --short
    if confirm "Run git pull --ff-only in $NVIM_CONFIG_DIR?" "y"; then
      before="$(git -C "$NVIM_CONFIG_DIR" rev-parse HEAD)"
      if git -C "$NVIM_CONFIG_DIR" pull --ff-only; then
        after="$(git -C "$NVIM_CONFIG_DIR" rev-parse HEAD)"
      else
        warn "git pull --ff-only failed; resolve local changes manually. Continuing with the current checkout."
      fi
    else
      warn "Skipping git pull."
    fi
  fi

  [[ -n "${NVIM_PERSONAL_HANDED_OVER:-}" ]] && return 0
  local target="$NVIM_CONFIG_DIR/bootstrap.sh"
  [[ -x "$target" ]] || return 0
  if same_path "$SCRIPT_DIR" "$NVIM_CONFIG_DIR"; then
    # This script is the checkout: if the pull changed it, run the new version.
    [[ -n "$after" && "$before" != "$after" ]] || return 0
    log "Config updated ($before -> $after); restarting with the new script"
  elif ! cmp -s "$SCRIPT_DIR/$(basename -- "$SCRIPT_PATH")" "$target"; then
    log "Continuing with $target, the script of the config being updated (it differs from $SCRIPT_DIR)"
  else
    return 0
  fi
  NVIM_PERSONAL_HANDED_OVER=1 exec "$target" "${ORIGINAL_ARGS[@]}" --skip-repo
}

# ---------------------------------------------------------------------------
# Headless Neovim steps
# ---------------------------------------------------------------------------

# nvim_step NAME: run require('nvim-personal.bootstrap').run(NAME) headlessly,
# logging to $LOG_DIR/NAME.log. Returns Neovim's exit status.
nvim_step() {
  local step="$1"
  local logfile="$LOG_DIR/$step.log"
  local nvim_mode="install"
  [[ "$MODE" == "update" && ! ("$step" == "plugins" && "$RESTORE_LOCK" == "true") ]] && nvim_mode="update"

  NVIM_PERSONAL_BOOTSTRAP=1 NVIM_PERSONAL_MODE="$nvim_mode" \
    nvim --headless -c "lua require('nvim-personal.bootstrap').run('$step')" 2>&1 |
    tee "$logfile"
  return "${PIPESTATUS[0]}"
}

run_neovim_steps() {
  command -v nvim >/dev/null 2>&1 || die "nvim is not on PATH (did --skip-neovim-install skip it?)"
  [[ -f "$NVIM_CONFIG_DIR/lua/nvim-personal/bootstrap.lua" ]] ||
    die "$NVIM_CONFIG_DIR does not contain this config (lua/nvim-personal/bootstrap.lua missing)."

  log "Using $(nvim --version | head -n1) from $(command -v nvim)"

  if [[ "$SKIP_PLUGINS" == "true" ]]; then
    warn "Skipping plugins."
  else
    log "Plugins"
    nvim_step plugins || fail_step "Plugin install/restore failed (log: $LOG_DIR/plugins.log)."
  fi

  if [[ "$SKIP_MASON" == "true" ]]; then
    warn "Skipping Mason packages."
  else
    log "Mason packages (LSP servers, formatters, linters, debug adapters)"
    nvim_step tools || fail_step "Some Mason packages failed to install (log: $LOG_DIR/tools.log)."
  fi

  if [[ "$SKIP_TREESITTER" == "true" ]]; then
    warn "Skipping treesitter parsers."
  else
    log "Treesitter parsers"
    nvim_step parsers || fail_step "Some treesitter parsers failed to install (log: $LOG_DIR/parsers.log)."
  fi

  if [[ "$SKIP_VALIDATION" == "true" ]]; then
    warn "Skipping validation."
    return
  fi

  log "Smoke test: open Markdown, Go, Lua, shell, Java, Ruby and HTML files"
  nvim_step smoke || fail_step "Smoke test found problems (log: $LOG_DIR/smoke.log)."

  log "Writing health reports"
  NVIM_PERSONAL_BOOTSTRAP=1 nvim --headless \
    -c "checkhealth nvim-personal" -c "write! $LOG_DIR/checkhealth-nvim-personal.txt" -c "qall!" >/dev/null 2>&1 || true
  NVIM_PERSONAL_BOOTSTRAP=1 nvim --headless \
    -c "checkhealth" -c "write! $LOG_DIR/checkhealth-all.txt" -c "qall!" >/dev/null 2>&1 || true
  if [[ -f "$LOG_DIR/checkhealth-nvim-personal.txt" ]]; then
    local warnings errors
    warnings="$(grep -c 'WARNING' "$LOG_DIR/checkhealth-nvim-personal.txt" || true)"
    errors="$(grep -c 'ERROR' "$LOG_DIR/checkhealth-nvim-personal.txt" || true)"
    log "checkhealth nvim-personal: $errors error(s), $warnings warning(s) -> $LOG_DIR/checkhealth-nvim-personal.txt"
    grep -E 'WARNING|ERROR' "$LOG_DIR/checkhealth-nvim-personal.txt" >&2 || true
  else
    warn "Could not write the health report."
  fi
}

# ---------------------------------------------------------------------------

print_settings_summary() {
  printf '\nPersonal settings:\n' >&2
  if ((${#SETTINGS_SUMMARY[@]} > 0)); then
    printf '  %s\n' "${SETTINGS_SUMMARY[@]}" >&2
  fi
  if [[ -n "$FONT_NOTE" ]]; then
    printf '  Terminal font: not set, %s. Select "%s" in your\n  terminal'"'"'s preferences (over SSH: on the machine you connect from).\n' \
      "$FONT_NOTE" "$DEFAULT_TERMINAL_FONT" >&2
  fi
  if ((${#KEPT_CUSTOM[@]} > 0)); then
    printf '\nKept your customizations (they differ from the defaults):\n' >&2
    printf '  - %s\n' "${KEPT_CUSTOM[@]}" >&2
    printf 'To keep or reset each one: rerun without --yes. To change them: --customize.\n' >&2
  elif [[ "$CUSTOMIZE" != "true" ]]; then
    printf '  To change the font, login shell, leader key, colorscheme or hotkeys: --customize\n' >&2
  fi
  if [[ "$CUSTOMIZE" == "true" ]]; then
    printf '\nTo change any of these again: ./update.sh --customize (or ./bootstrap.sh --customize).\n' >&2
    printf 'Neovim settings are in %s/ (kept across updates); restart Neovim to\nsee them. A new terminal window shows the new font.\n' "$CUSTOM_DIR" >&2
  fi
}

print_summary() {
  cat >&2 <<EOF

------------------------------------------------------------------------
nvim-personal $MODE finished.

Logs:     $LOG_DIR
Binaries: $LOCAL_BIN (nvim, node, npm, go, tree-sitter, viv; java, python3.x, ruby where the system's are too old)

Open a new shell (or: source ~/.bashrc) so ~/.local/bin is on PATH, then:

  nvim
  :checkhealth nvim-personal     (alias :ConfigHealth)
  :Lazy   :Mason   :checkhealth vim.lsp
EOF
  print_settings_summary

  if ((${#FAILURES[@]} > 0)); then
    printf '\nCompleted with %d problem(s):\n' "${#FAILURES[@]}" >&2
    printf '  - %s\n' "${FAILURES[@]}" >&2
    if [[ "$MODE" == "update" ]]; then
      printf '\nIf plugin updates broke something: ./update.sh --restore-lock\n' >&2
    fi
  elif [[ "$MODE" == "update" && -d "$NVIM_CONFIG_DIR/.git" ]] &&
    ! git -C "$NVIM_CONFIG_DIR" diff --quiet -- lazy-lock.json 2>/dev/null; then
    printf '\nlazy-lock.json changed. Review and commit it:\n  git -C %s diff lazy-lock.json\n' "$NVIM_CONFIG_DIR" >&2
  fi
}

main() {
  log "Starting nvim-personal $MODE"

  detect_arch
  detect_distro
  detect_privileges

  WORK_DIR="$(mktemp -d)"
  trap 'rm -rf "$WORK_DIR"' EXIT
  LOG_DIR="$LOG_ROOT/$MODE-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$LOG_DIR" "$LOCAL_BIN" "$TOOLS_DIR"
  export PATH="$LOCAL_BIN:$PATH"

  if [[ "$MODE" == "update" ]]; then
    update_config_repo
  fi

  install_apt_dependencies
  install_neovim
  install_runtimes
  install_language_runtimes
  install_vivify
  install_nerd_font
  ensure_fd
  setup_python_provider
  ensure_shell_rc

  if [[ "$MODE" == "install" ]]; then
    install_config
  elif [[ ! -d "$NVIM_CONFIG_DIR" ]]; then
    die "$NVIM_CONFIG_DIR does not exist; run ./bootstrap.sh first."
  fi

  run_neovim_steps
  configure_personal_settings
  print_summary
  apply_pending_fonts

  ((${#FAILURES[@]} == 0))
}

main
