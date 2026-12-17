#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-pre-commit-hook.sh
# Description: the pre-commit hook setup-env.sh writes refuses a leaking commit,
#              and refuses every commit when it cannot scan.
# -----------------------------------------------------------------------------
# The hook is the local half of the leak gate, so it is run for real, in a
# throwaway repo, with the env-scan of the installed gu package.
#
# Usage: tests/test-pre-commit-hook.sh
# Needs: gu installed (or GU_BIN_DIR pointing at a checkout's bin)
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"
# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/gu.bash
source "$REPO/lib/gu.bash"

SCAN="$(gu_tool env-scan)" \
  || { echo "gu is not installed. Fix: env-install gu, or set GU_BIN_DIR (scripts/fetch-gu.sh)" >&2; exit 1; }

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/pre-commit-hook-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1
# The hook finds env-scan here, as CI's does.
export GU_BIN_DIR="${SCAN%/*}"
mkdir -p "$HOME"

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else
    echo "  FAIL $1"; fail=$((fail + 1))
    printf '%s\n' "${out:-}" | tail -10 | sed 's/^/       | /'
  fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

git init -q "$T/repo" || exit 1
cd "$T/repo" || exit 1
git config user.email ci@example.invalid  # env-scan:ignore - .invalid is reserved and unroutable
git config user.name CI
printf 'zzz-blocklist-probe\n' > .blocklist.local
printf '.blocklist.local\n' > .gitignore
hook_body > .git/hooks/pre-commit
chmod 755 .git/hooks/pre-commit

# commit -> try to commit what is staged; sets rc and out.
commit() { out="$(git commit -q -m change 2>&1)"; rc=$?; }
unstage() { git reset -q; rm -f "$1"; }

echo hello > safe.txt; git add safe.txt .gitignore
commit
check "a clean commit is allowed" '[ "$rc" -eq 0 ]'

# AWS's own published documentation example, not a credential. It has to look
# real, to prove the hook refuses it.
echo 'aws_key = AKIAIOSFODNN7EXAMPLE' > leak.txt; git add leak.txt  # env-scan:ignore
commit
check "a secret is refused" '[ "$rc" -ne 0 ]'
unstage leak.txt

echo 'host zzz-blocklist-probe.example' > host.txt; git add host.txt
commit
check "a blocklisted term is refused" '[ "$rc" -ne 0 ]'
unstage host.txt

echo more > other.txt; git add other.txt
export GU_BIN_DIR="$T/no-such-bin"
commit
check "without env-scan even a clean commit is refused" '[ "$rc" -ne 0 ]'
check "and the message says how to install it" 'contains "$out" "env-install gu"'

echo "setup-env.sh --only hooks over a hook that is already there"
# A copy of this tree as its own repo, so the real checkout's hook is untouched.
E="$T/env"
mkdir -p "$E"
(cd "$REPO" && git ls-files -z | tar --null -T - -cf -) | tar -x -C "$E" || exit 1
git init -q "$E" || exit 1
H="$E/.git/hooks/pre-commit"
export GU_BIN_DIR="${SCAN%/*}" SETUP_ENV_LOG="$T/setup-env.log" SETUP_ENV_MANIFEST="$T/setup-env.manifest"
hooks_step() { out="$(BU="$E" bash "$E/setup-env.sh" --only hooks -y -d "$E" </dev/null 2>&1)"; rc=$?; }

# The hook env wrote before gu moved out: it passes when bin/env-scan is gone.
cat > "$H" <<'OLD'
#!/bin/sh
# Installed by setup-env.sh (hooks step). Do not edit: it is rewritten.
[ -f bin/env-scan ] || exit 0
OLD
chmod 755 "$H"
hooks_step
check "env's own old hook is updated, even with -y" '[ "$rc" -eq 0 ] && [ "$(cat "$H")" = "$(hook_body)" ]'
check "and the old one is kept as a backup"         'ls "$H".bak-* >/dev/null 2>&1'

printf '#!/bin/sh\nexit 0\n' > "$H"
hooks_step
check "a hook somebody else wrote is left alone with -y" '[ "$rc" -eq 0 ] && [ "$(cat "$H")" = "$(printf "#!/bin/sh\nexit 0")" ]'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
