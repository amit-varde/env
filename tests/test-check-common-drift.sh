#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-check-common-drift.sh
# Description: tests/check-common-drift.sh finds a good-utils to compare with
#              on its own, and still says so when it cannot.
# -----------------------------------------------------------------------------
# A release gate runs every test with whatever environment the developer has,
# which has neither CI nor GOOD_UTILS_DIR in it. A check
# that needs one of them refused the release for no fault in the repo.
#
# The copy under test is put in a fixture repo whose common-drift.yaml names a
# local upstream, so the clone is real and nothing touches the network.
#
# Usage: tests/test-check-common-drift.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/common-drift-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT

export HOME="$T/home"
export GIT_CONFIG_NOSYSTEM=1
export GIT_TERMINAL_PROMPT=0
export SETUP_ENV_LOG="$T/setup-env.log"
mkdir -p "$HOME"
git config --global user.name  "env tests"
git config --global user.email "tests@env.invalid"   # env-scan:ignore - .invalid is reserved and unroutable
git config --global init.defaultBranch main

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else
    echo "  FAIL $1"; fail=$((fail + 1))
    printf '%s\n' "rc=${rc:-n/a}" "${out:-}" | tail -20 | sed 's/^/       | /'
  fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

# ---- the fixture ------------------------------------------------------------
# ENVFIX stands in for this repo, UPSTREAM for good-utils on GitHub, LOCAL for a
# checkout of it that has drifted. drift_probe is the function they share.
ENVFIX="$T/env"
UPSTREAM="$T/upstream"
LOCAL="$T/local"
mkdir -p "$ENVFIX/tests" "$UPSTREAM/lib" "$LOCAL/lib"
cp -R "$REPO/lib" "$ENVFIX/lib"
cp "$REPO/tests/check-common-drift.sh" "$ENVFIX/tests/"
printf '\ndrift_probe() {\n    echo probe-one\n}\n' >> "$ENVFIX/lib/common.bash"
cp "$ENVFIX/lib/common.bash" "$UPSTREAM/lib/common.bash"
# The whole-file copy: present on both sides and the same, until a test says not.
cp "$ENVFIX/lib/term-colors.bash" "$UPSTREAM/lib/term-colors.bash"
cp "$ENVFIX/lib/term-colors.bash" "$LOCAL/lib/term-colors.bash"
sed 's/echo probe-one/echo probe-two/' "$ENVFIX/lib/common.bash" > "$LOCAL/lib/common.bash"
(
  cd "$UPSTREAM" || exit 1
  git init -q .
  git add -A && git commit -q -m "good-utils"
) || { echo "could not build the fixture upstream" >&2; exit 1; }

# conf URL: the fixture's settings, with good-utils at URL.
conf() {
  printf 'upstream:\n  repo_url: "%s"\n  ref: main\n  file: lib/common.bash\nwhole_files:\n  - lib/term-colors.bash\nmin_shared: 1\n' "$1" \
      > "$ENVFIX/tests/common-drift.yaml"
}
# run [VAR=VALUE...]: the check, with neither CI nor GOOD_UTILS_DIR inherited.
run() { env -u CI -u GOOD_UTILS_DIR "$@" bash "$ENVFIX/tests/check-common-drift.sh" 2>&1; }

echo "with neither CI nor GOOD_UTILS_DIR"
conf "file://$UPSTREAM"
out="$(run)"; rc=$?
check "it clones upstream and compares"  '[ "$rc" -eq 0 ] && contains "$out" "good-utils: file://" && contains "$out" "same     drift_probe"'

echo "as CI runs it"
out="$(run CI=1)"; rc=$?
check "CI=1 does the same"               '[ "$rc" -eq 0 ] && contains "$out" "good-utils: file://"'

echo "GOOD_UTILS_DIR wins over a clone"
conf "file://$T/no-such-repo"
out="$(run GOOD_UTILS_DIR="$LOCAL")"; rc=$?
check "the checkout is compared, drift and all" \
      '[ "$rc" -eq 1 ] && contains "$out" "DRIFT    drift_probe"'
out="$(run GOOD_UTILS_DIR="$T/no-such-dir")"; rc=$?
check "a GOOD_UTILS_DIR with no copy is exit 2, not a clone" \
      '[ "$rc" -eq 2 ] && contains "$out" "no good-utils checkout at GOOD_UTILS_DIR"'

echo "a whole-file copy that drifted"
cp "$ENVFIX/lib/common.bash" "$LOCAL/lib/common.bash"
echo '# only here' >> "$LOCAL/lib/term-colors.bash"
out="$(run GOOD_UTILS_DIR="$LOCAL")"; rc=$?
check "one extra line is drift" \
      '[ "$rc" -eq 1 ] && contains "$out" "DRIFT    lib/term-colors.bash"'

echo "no copy to be had"
out="$(run)"; rc=$?
check "a failed clone is exit 2 and says how to go on" \
      '[ "$rc" -eq 2 ] && contains "$out" "could not clone" && contains "$out" "GOOD_UTILS_DIR"'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
