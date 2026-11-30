#!/usr/bin/env bash
set -euo pipefail

# update.sh - update an installed nvim-personal setup.
#
# This is bootstrap.sh in update mode; both share one implementation. It:
#   - git pulls ~/.config/nvim (and restarts with the new script if it changed)
#   - brings the pinned Neovim, Node.js, Go, tree-sitter and Vivify up to the
#     versions pinned in bootstrap.sh
#   - updates plugins with Lazy sync (rewrites lazy-lock.json; review and commit
#     it), or with --restore-lock restores plugins to lazy-lock.json instead
#   - updates Mason packages and treesitter parsers, then runs the smoke test
#
# All bootstrap.sh options work here; see ./update.sh --help.

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec "$script_dir/bootstrap.sh" --update "$@"
