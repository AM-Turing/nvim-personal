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

# ---------------------------------------------------------------------------

readonly SSH_REPO="git@github.com:AM-Turing/nvim-personal.git"
readonly HTTPS_REPO="https://github.com/AM-Turing/nvim-personal.git"

readonly NVIM_CONFIG_DIR="$HOME/.config/nvim"
readonly NVIM_PYTHON_VENV="$HOME/.local/share/nvim/python/venv"
readonly LOCAL_BIN="$HOME/.local/bin"
readonly TOOLS_DIR="$HOME/tools"
readonly FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
readonly LOG_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/nvim-personal/logs"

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
  --update                 Update mode: git pull ~/.config/nvim, refresh the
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
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes | -y) ASSUME_YES="true" ;;
    --update) MODE="update" ;;
    --restore-lock) RESTORE_LOCK="true" ;;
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
  if ! curl -fsSL --retry 3 --retry-delay 2 -o "$dest" "$url"; then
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
  write_rc_block "$HOME/.bashrc"
  if [[ -f "$HOME/.zshrc" || "$(basename "${SHELL:-}")" == "zsh" ]]; then
    write_rc_block "$HOME/.zshrc"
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

install_config() {
  resolve_config_source

  if same_path "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR"; then
    log "Running from $NVIM_CONFIG_DIR itself; the config is already in place."
    return
  fi

  mkdir -p "$(dirname "$NVIM_CONFIG_DIR")"

  if [[ ! -e "$NVIM_CONFIG_DIR" && ! -L "$NVIM_CONFIG_DIR" ]]; then
    log "Installing config to $NVIM_CONFIG_DIR"
    cp -a "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR"
    return
  fi

  if diff -rq --exclude=.git "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR" >/dev/null 2>&1; then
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
      cp -a "$CONFIG_SOURCE" "$NVIM_CONFIG_DIR"
      log "Installed config to $NVIM_CONFIG_DIR"
      ;;
    upgrade-in-place)
      log "Backing up existing config to $backup"
      cp -a "$NVIM_CONFIG_DIR" "$backup"
      rsync -a --delete --exclude .git "$CONFIG_SOURCE/" "$NVIM_CONFIG_DIR/"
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

Terminal font: select "JetBrainsMono Nerd Font" in your terminal's profile
settings so icons in Neo-tree, lualine and the dashboard render.
EOF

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
  print_summary

  ((${#FAILURES[@]} == 0))
}

main
