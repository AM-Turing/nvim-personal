#!/usr/bin/env bash
set -euo pipefail

# tests/container-test.sh IMAGE [root|user] [repo|config]
#
# Run ./bootstrap.sh --yes in a fresh Docker container, then run it a second
# time to check that a re-run on a bootstrapped machine is also clean. Then
# exercise update mode:
#
#   - ~/.config/nvim becomes a git checkout tracking a local "origin", and one
#     upstream commit that changes bootstrap.sh is pushed there;
#   - ./update.sh --yes must pull it and continue with the pulled script (a
#     restart when run from ~/.config/nvim, a hand-over when run from ~/src);
#   - ./update.sh --yes --restore-lock must leave the plugins at the committed
#     lazy-lock.json (the plugin step verifies every commit) and the lockfile
#     unmodified.
#
#   IMAGE   debian:12, debian:13, ubuntu:22.04, ubuntu:24.04, ubuntu:26.10, ...
#   root    run as root (no sudo installed, like the stock images)
#   user    run as a non-root user with passwordless sudo
#   repo    checkout at ~/src/nvim-personal (the usual clone-then-run flow)
#   config  checkout cloned straight into ~/.config/nvim (README's alternative)
#
# The working tree is copied in as-is (tracked and untracked files that are not
# gitignored), so uncommitted changes are what gets tested.
#
# Environment:
#   DOCKER_NETWORK  docker --network value (default: host; the default bridge
#                   network has no DNS on some machines)
#   KEEP_LOGS_DIR   copy the bootstrap logs here after the run

image="${1:?usage: $0 IMAGE [root|user] [repo|config]}"
as="${2:-user}"
location="${3:-repo}"
[[ "$as" =~ ^(root|user)$ ]] || {
  echo "second argument must be root or user" >&2
  exit 2
}
[[ "$location" =~ ^(repo|config)$ ]] || {
  echo "third argument must be repo or config" >&2
  exit 2
}

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Snapshot of the working tree, without the local-only files.
git -C "$repo_root" ls-files -z --cached --others --exclude-standard |
  grep -zv -e '^\.claude/' -e '^\.handoff/' -e '^HANDOFF_PROMPT\.md$' |
  tar -C "$repo_root" --null -T - -czf "$work/src.tgz"

cat >"$work/run.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
as="$1" location="$2"

if [[ "$as" == "user" ]]; then
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq sudo >/dev/null
  useradd -m -s /bin/bash tester
  echo 'tester ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/tester
  run_as() { sudo -u tester -H bash -lc "$1"; }
  home=/home/tester
else
  run_as() { bash -lc "$1"; }
  home=/root
fi

case "$location" in
  repo) dest="$home/src/nvim-personal" ;;
  config) dest="$home/.config/nvim" ;;
esac
save_logs() {
  cp -r "$home/.local/state/nvim-personal/logs" /work/logs 2>/dev/null || true
  chmod -R a+rwX /work/logs 2>/dev/null || true # host user must be able to delete them
}

mkdir -p "$dest"
tar -xzf /work/src.tgz -C "$dest"
[[ "$as" == "user" ]] && chown -R tester:tester "$home"

for run in 1 2; do
  echo "=================== bootstrap run $run ($as, $location) ==================="
  start=$SECONDS
  if run_as "cd '$dest' && ./bootstrap.sh --yes"; then
    echo "=== run $run: exit 0 after $((SECONDS - start))s"
  else
    status=$?
    echo "=== run $run: FAILED with exit $status after $((SECONDS - start))s"
    save_logs
    exit "$status"
  fi
done

echo "=================== update mode ($as, $location) ==================="
cat >/tmp/setup-origin.sh <<'SETUP'
#!/usr/bin/env bash
set -euo pipefail
cfg="$HOME/.config/nvim"
git config --global user.name tester
git config --global user.email tester@example.invalid
git config --global init.defaultBranch master
cd "$cfg"
git init -q
git add -A
git commit -qm "installed config"
git clone -q --bare . "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git fetch -q origin
git branch -q -u origin/master
git clone -q "$HOME/origin.git" "$HOME/upstream"
cd "$HOME/upstream"
echo "# upstream change pushed by tests/container-test.sh" >>bootstrap.sh
git commit -qam "upstream change"
git push -q origin master
git rev-parse HEAD
SETUP
chmod 0755 /tmp/setup-origin.sh
upstream_head="$(run_as /tmp/setup-origin.sh | tail -n1)"

fail_update() {
  echo "=== update: FAILED: $*"
  save_logs
  exit 1
}

start=$SECONDS
status=0
run_as "cd '$dest' && ./update.sh --yes" >/tmp/update1.log 2>&1 || status=$?
cat /tmp/update1.log
[[ "$status" == 0 ]] || fail_update "./update.sh --yes exited $status"
grep -qE 'restarting with the new script|Continuing with .*/bootstrap.sh' /tmp/update1.log ||
  fail_update "update did not switch to the pulled bootstrap.sh"
head_now="$(run_as "git -C ~/.config/nvim rev-parse HEAD")"
[[ "$head_now" == "$upstream_head" ]] || fail_update "$home/.config/nvim is at $head_now, expected $upstream_head"
echo "=== update: exit 0 after $((SECONDS - start))s, pulled $upstream_head"

start=$SECONDS
status=0
run_as "cd '$dest' && ./update.sh --yes --restore-lock" >/tmp/update2.log 2>&1 || status=$?
cat /tmp/update2.log
[[ "$status" == 0 ]] || fail_update "./update.sh --yes --restore-lock exited $status"
grep -q 'Restoring plugins to lazy-lock.json' /tmp/update2.log || fail_update "--restore-lock did not restore plugins"
run_as "git -C ~/.config/nvim diff --quiet -- lazy-lock.json" ||
  fail_update "lazy-lock.json differs from the committed one after --restore-lock"
echo "=== update --restore-lock: exit 0 after $((SECONDS - start))s"

save_logs
EOF
chmod +x "$work/run.sh"

status=0
docker run --rm --network "${DOCKER_NETWORK:-host}" -v "$work:/work" "$image" \
  /work/run.sh "$as" "$location" || status=$?

if [[ -n "${KEEP_LOGS_DIR:-}" && -d "$work/logs" ]]; then
  mkdir -p "$KEEP_LOGS_DIR"
  cp -r "$work/logs/." "$KEEP_LOGS_DIR/"
fi
exit "$status"
