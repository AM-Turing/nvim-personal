#!/usr/bin/env bash
set -euo pipefail

# tests/runtime-rollback-test.sh IMAGE
#
# Check that bootstrap.sh's Java/Python/Ruby installs validate what they
# install and roll back cleanly when that fails. Runs as root in a fresh
# container (debian:12 and ubuntu:22.04 are the releases that need them):
#
#   1. fresh install, validation made impossible (minimum versions raised):
#      non-zero exit, no ~/tools/<runtime>, no links, the apt packages the step
#      added are purged again; on a release without Java 25 the fallback JDK
#      from apt is installed
#   2. the real script: all three install, validate and are linked
#   3. "upgrade" to other real releases (valid checksums) that build but fail
#      validation: the version from step 2 stays installed, linked and working,
#      and none of its build dependencies are removed
#   4. the real script again: everything is already installed (idempotent)
#
# The script under test is modified only inside the container. Only the
# runtime steps run; the Neovim plugin/Mason/treesitter steps are skipped.
#
# Environment: DOCKER_NETWORK (default host), as for container-test.sh.

image="${1:?usage: $0 IMAGE}"
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

git -C "$repo_root" ls-files -z --cached --others --exclude-standard |
  grep -zv -e '^\.claude/' -e '^\.handoff/' -e '^HANDOFF_PROMPT\.md$' |
  tar -C "$repo_root" --null -T - -czf "$work/src.tgz"

cat >"$work/run.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

src=/root/src/nvim-personal
mkdir -p "$src"
tar -xzf /work/src.tgz -C "$src"
cd "$src"
cp bootstrap.sh /work/bootstrap.orig.sh

flags=(--yes --skip-vivify-install --skip-nerd-font-install --skip-python
  --skip-lazy --skip-mason --skip-treesitter --skip-validation)
bin=/root/.local/bin
tools=/root/tools

fail() { echo "ROLLBACK TEST FAILED: $*"; exit 1; }
ok() { echo "ok: $*"; }
installed() { [[ "$(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null)" == "ii " ]]; }

# run NAME: run the (possibly modified) script, log to /work/NAME.log, print the exit status.
run() {
  local status=0
  ./bootstrap.sh "${flags[@]}" >"/work/$1.log" 2>&1 || status=$?
  echo "$status"
}

set_var() { sed -i "s|^readonly $1=.*|readonly $1=\"$2\"|" bootstrap.sh; }
impossible_minimums() {
  sed -i 's/^readonly JAVA_MIN_MAJOR=.*/readonly JAVA_MIN_MAJOR=99/' bootstrap.sh
  set_var PYTHON_MIN 3.99
  set_var RUBY_MIN 9.9
}

pin() { awk -F'"' -v k="readonly $1=" 'index($0, k) == 1 {print $2; exit}' /work/bootstrap.orig.sh; }
temurin="$(pin TEMURIN_VERSION)" python="$(pin PYTHON_VERSION)" ruby="$(pin RUBY_VERSION)"
py_mm="${python%.*}"
links=(java javac "python$py_mm" "pip$py_mm" ruby gem)

check_purged() {
  local log="$1" line pkgs pkg
  while IFS= read -r line; do
    pkgs="${line#*: }"
    for pkg in $pkgs; do
      installed "$pkg" && fail "$pkg was added by a failed step and is still installed"
    done
    ok "purged after rollback: $pkgs"
  done < <(grep -o 'Removing the apt packages added for [^:]*: .*' "$log" || true)
}

# Runtimes the real script installs on this release (set after scenario 2).
managed=()
label_of() {
  case "$1" in
    java) echo "Temurin JDK $temurin" ;;
    python) echo "Python $python" ;;
    ruby) echo "Ruby $ruby" ;;
  esac
}

check_live() {
  local r v
  for r in "${managed[@]}"; do
    case "$r" in
      java)
        v="$("$bin/java" -version 2>&1 | head -n1)"
        [[ "$(readlink -f "$bin/java")" == "$tools/java/jdk-$temurin/bin/java" ]] || fail "java link: $(readlink -f "$bin/java")"
        [[ "$v" == *'"25'* ]] || fail "java -version: $v"
        [[ "$(command -v java)" == "$bin/java" ]] || fail "java on PATH: $(command -v java)"
        ;;
      python)
        [[ "$(readlink -f "$bin/python$py_mm")" == "$tools/python/$python/bin/python$py_mm" ]] || fail "python link"
        v="$("$bin/python$py_mm" -c 'import ssl, sys; print("%d.%d.%d" % sys.version_info[:3])')"
        [[ "$v" == "$python" ]] || fail "python version: $v"
        ;;
      ruby)
        [[ "$(readlink -f "$bin/ruby")" == "$tools/ruby/$ruby/bin/ruby" ]] || fail "ruby link"
        v="$("$bin/ruby" -ropenssl -e 'print RUBY_VERSION')"
        [[ "$v" == "$ruby" ]] || fail "ruby version: $v"
        [[ "$(command -v gem)" == "$bin/gem" ]] || fail "gem on PATH: $(command -v gem)"
        ;;
    esac
    ok "live and working: $(label_of "$r")"
  done
}
export PATH="$bin:$PATH"

echo "=== 1. fresh install, validation fails"
impossible_minimums
status="$(run s1)"
[[ "$status" != 0 ]] || fail "exit 0 although every runtime failed validation"
for label in "Temurin JDK $temurin" "Python $python" "Ruby $ruby"; do
  grep -qF "$label: validation failed; rolling back" /work/s1.log || fail "no rollback message for $label"
done
for r in java python ruby; do [[ ! -e "$tools/$r" ]] || fail "$tools/$r left behind"; done
for l in "${links[@]}"; do [[ ! -e "$bin/$l" && ! -L "$bin/$l" ]] || fail "link $bin/$l left behind"; done
grep -q 'Removing the apt packages added for Python' /work/s1.log || fail "Python's build dependencies were not purged"
check_purged /work/s1.log
if grep -q 'will be installed from Eclipse Adoptium' /work/s1.log; then
  grep -q 'so that at least an older java is available' /work/s1.log || fail "no fallback JDK"
  java -version 2>&1 | head -n1
  ok "fallback JDK from apt installed"
fi
ok "scenario 1 (exit $status)"

echo "=== 2. real install"
cp /work/bootstrap.orig.sh bootstrap.sh
status="$(run s2)"
[[ "$status" == 0 ]] || { tail -n 40 /work/s2.log; fail "real install exited $status"; }
for r in java python ruby; do
  grep -qF "Installing $(label_of "$r") into" /work/s2.log && managed+=("$r")
done
((${#managed[@]} > 0)) || fail "the real install installed no runtime; this release does not need the feature"
ok "this release needs: ${managed[*]}"
check_live
ok "scenario 2"

echo "=== 3. upgrade that builds but fails validation"
impossible_minimums
set_var TEMURIN_VERSION "25.0.5+8"
set_var TEMURIN_SHA256_x64 68982529869257d0ee6b824ec5aa270ff8b118bb438670da0b97ebdab178d7fb
set_var PYTHON_VERSION 3.13.17
set_var PYTHON_SHA256 6020bd10aff3bf4821be16f088ebb1591beb7b811dcd8fab1da8f7c22a7b27e7
set_var RUBY_VERSION 3.4.8
set_var RUBY_SHA256 53c4ddad41fbb6189f1f5ee0db57a51d54bd1f87f8755b3d68604156a35b045b
status="$(run s3)"
[[ "$status" != 0 ]] || fail "exit 0 although every upgrade failed validation"
for label in "Temurin JDK 25.0.5+8" "Python 3.13.17" "Ruby 3.4.8"; do
  grep -qF "$label: validation failed; rolling back" /work/s3.log || fail "no rollback message for $label"
done
# An upgrade of a managed runtime must not purge the working install's build
# dependencies. (Runtimes not managed here are fresh attempts again and may.)
for r in "${managed[@]}"; do
  case "$r" in
    java) l="Temurin JDK 25.0.5+8" ;;
    python) l="Python 3.13.17" ;;
    ruby) l="Ruby 3.4.8" ;;
  esac
  grep -qF "Removing the apt packages added for $l" /work/s3.log && fail "build dependencies of the working $r were removed"
done
for d in "$tools/java/jdk-25.0.5+8" "$tools/python/3.13.17" "$tools/ruby/3.4.8"; do
  [[ ! -e "$d" ]] || fail "$d left behind"
done
check_live
ok "scenario 3 (exit $status)"

echo "=== 4. rerun"
cp /work/bootstrap.orig.sh bootstrap.sh
status="$(run s4)"
[[ "$status" == 0 ]] || { tail -n 40 /work/s4.log; fail "rerun exited $status"; }
for r in "${managed[@]}"; do
  grep -qF "$(label_of "$r") already installed" /work/s4.log || fail "$(label_of "$r") was reinstalled on rerun"
done
check_live
ok "scenario 4"
echo "ROLLBACK TEST PASSED"
EOF
chmod +x "$work/run.sh"

status=0
docker run --rm --network "${DOCKER_NETWORK:-host}" -v "$work:/work" "$image" /work/run.sh || status=$?
if [[ -n "${KEEP_LOGS_DIR:-}" ]]; then
  mkdir -p "$KEEP_LOGS_DIR"
  cp "$work"/s*.log "$KEEP_LOGS_DIR/" 2>/dev/null || true
fi
exit "$status"
