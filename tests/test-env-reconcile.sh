#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-env-reconcile.sh
# Description: env-reconcile decides which installed skel copies come back
# -----------------------------------------------------------------------------
# What is proved here, against a throwaway checkout and a throwaway HOME:
#   - a copy you edited, of a repo file that has not changed, is an import, and
#     --import writes it back and updates the install record
#   - the dotfile block setup adds is not an edit, and is not written back
#   - an edit outside that block is written back without the block
#   - a newer repo file is kept; both sides changing is a conflict
#   - a home path or a token is reported and not written
#   - an SSH host file is never imported
#   - a record from before skel/ still names the skel file
#   - --import writes nothing when there are no scan patterns
#
# No network. The scan patterns are a stand-in gu package on PATH.
#
# Usage: tests/test-env-reconcile.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/env-reconcile-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; printf '%s\n' "$3" | sed 's/^/       /'; fail=$((fail + 1)); fi
}

REPO="$T/repo"
mkdir -p "$REPO/bin" "$REPO/lib" "$REPO/skel/dotfiles" "$REPO/skel/ssh/config.d"
cp -R "$SRC/lib/." "$REPO/lib/"
cp "$SRC/bin/env-reconcile" "$REPO/bin/env-reconcile"
chmod +x "$REPO/bin/env-reconcile"
printf '#!/usr/bin/env bash\n' > "$REPO/setup-env.sh"
printf '#!/usr/bin/env bash\n' > "$REPO/env.sh"

# A gu that only answers --prefix, so the script loads this file and no other.
FAKE="$T/fake-gu"
mkdir -p "$FAKE/plugins/gu/bin" "$FAKE/lib"
cat > "$FAKE/plugins/gu/bin/gu" <<'EOF'
#!/bin/bash
[ "${1:-}" = --prefix ] && { cd "$(dirname "$0")/.." && pwd; exit 0; }
exit 0
EOF
chmod +x "$FAKE/plugins/gu/bin/gu"
cat > "$FAKE/lib/scan-patterns.bash" <<'EOF'
SECRET_RE='TESTSECRET'
ASSIGN_RE='(token|secret)[A-Za-z0-9_]*[[:space:]]*[=:][[:space:]]*[^[:space:]]{6,}'
PATH_RE='/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+'
PATH_OK_RE='^/(Users|home)/username$'
EMAIL_RE='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
EMAIL_OK_RE='^(you@example\.com)$'
blocklist_pattern() { return 0; }
EOF

export HOME="$T/home" BU="$REPO" ENV_DIR="$REPO"
export ENV_STATE_FILE="$T/installed.tsv"
export PATH="$FAKE/plugins/gu/bin:/usr/bin:/bin"
mkdir -p "$HOME"
TOOL="$REPO/bin/env-reconcile"

sha() { shasum -a 256 < "$1" | awk '{print $1}'; }
rec() { # dst sha src
  printf '%s\t%s\t%s\t2026-01-01 00:00:00\n' "$1" "$2" "$3" > "$ENV_STATE_FILE"
}
run() {
  out="$("$TOOL" "$@" 2>&1)"
  rc=$?
}

BEGIN='# >>> env dotfiles (setup-env.sh) >>>'
END='# <<< env dotfiles (setup-env.sh) <<<'

printf 'alias a=b\n' > "$REPO/skel/dotfiles/alias"
ALIAS="$HOME/.config/env/aliases"
mkdir -p "$(dirname "$ALIAS")"
cp "$REPO/skel/dotfiles/alias" "$ALIAS"
rec "$ALIAS" "$(sha "$ALIAS")" "$REPO/skel/dotfiles/alias"
run
check "an unchanged copy is quiet" '[ "$rc" -eq 0 ] && ! printf "%s\n" "$out" | grep -q "^import"' "$out"

printf 'alias a=c\n' > "$ALIAS"
run
check "a local edit is an import" '[ "$rc" -eq 1 ] && printf "%s\n" "$out" | grep -q "^import .*~/.config/env/aliases -> skel/dotfiles/alias$"' "$out"
before="$(cat "$REPO/skel/dotfiles/alias")"
run --import
check "import writes the edit into skel" '[ "$rc" -eq 0 ] && [ "$(cat "$REPO/skel/dotfiles/alias")" = "alias a=c" ]' "$out"
check "and the record now matches the copy" 'grep -q "$(sha "$ALIAS")" "$ENV_STATE_FILE"' "$(cat "$ENV_STATE_FILE")"
run
check "the same copy is not an import again" '[ "$rc" -eq 0 ] && ! printf "%s\n" "$out" | grep -q "^import"' "$out"
printf '%s\n' "$before" > "$REPO/skel/dotfiles/alias"

# Dotfile block: setup's markers are not an edit of the repo file.
printf 'line1\n' > "$REPO/skel/dotfiles/zshrc"
ZSH="$HOME/.zshrc"
{ printf 'line1\n%s\nblock\n%s\n' "$BEGIN" "$END"; } > "$ZSH"
rec "$ZSH" "$(sha "$REPO/skel/dotfiles/zshrc")" "$REPO/skel/dotfiles/zshrc"
run --all
check "the generated block alone is not an import" '[ "$rc" -eq 0 ] && printf "%s\n" "$out" | grep -q "^block "' "$out"
cp "$REPO/skel/dotfiles/zshrc" "$T/zshrc.skel"
run --import
check "import does not write the block into skel" '[ "$rc" -eq 0 ] && cmp -s "$REPO/skel/dotfiles/zshrc" "$T/zshrc.skel"' "$out"

{ printf 'line1\n%s\nblock\n%s\nline2\n' "$BEGIN" "$END"; } > "$ZSH"
run --import
check "an edit outside the block is written without the block" '[ "$rc" -eq 0 ] && [ "$(cat "$REPO/skel/dotfiles/zshrc")" = "line1
line2" ]' "$out"

# Repo moved on, copy did not.
printf 'line1\n' > "$REPO/skel/dotfiles/alias"
cp "$REPO/skel/dotfiles/alias" "$ALIAS"
rec "$ALIAS" "$(sha "$ALIAS")" "$REPO/skel/dotfiles/alias"
printf 'line1\nfrom-repo\n' > "$REPO/skel/dotfiles/alias"
run --import
check "a newer repo file is kept" '[ "$rc" -eq 0 ] && printf "%s\n" "$out" | grep -q "^keep " && [ "$(cat "$REPO/skel/dotfiles/alias")" = "line1
from-repo" ]' "$out"

# Both changed.
printf 'line1\n' > "$REPO/skel/dotfiles/alias"
rec "$ALIAS" "$(sha "$REPO/skel/dotfiles/alias")" "$REPO/skel/dotfiles/alias"
printf 'line1\nfrom-repo\n' > "$REPO/skel/dotfiles/alias"
printf 'line1\nfrom-me\n' > "$ALIAS"
run --import
check "both sides changing is a conflict and skel stays" \
  '[ "$rc" -eq 1 ] && printf "%s\n" "$out" | grep -q "^conflict " && [ "$(cat "$REPO/skel/dotfiles/alias")" = "line1
from-repo" ]' "$out"

# Home path and a token.
printf 'alias a=b\n' > "$REPO/skel/dotfiles/alias"
rec "$ALIAS" "$(sha "$REPO/skel/dotfiles/alias")" "$REPO/skel/dotfiles/alias"
printf 'alias a=/Users/someone/bin\n' > "$ALIAS"
run --import
check "a home path is not written" \
  '[ "$rc" -eq 1 ] && printf "%s\n" "$out" | grep -q "^review .*home-path" && [ "$(cat "$REPO/skel/dotfiles/alias")" = "alias a=b" ]' "$out"
printf 'token=TESTSECRET\n' > "$ALIAS"
run --import
check "a token is not written" \
  '[ "$rc" -eq 1 ] && printf "%s\n" "$out" | grep -q "^review .*secret" && [ "$(cat "$REPO/skel/dotfiles/alias")" = "alias a=b" ]' "$out"

# SSH host file.
printf 'Host box\n' > "$REPO/skel/ssh/config.d/box.conf"
BOX="$HOME/.ssh/config.d/box.conf"
mkdir -p "$(dirname "$BOX")"
printf 'Host box\n  User me\n' > "$BOX"
rec "$BOX" "$(sha "$REPO/skel/ssh/config.d/box.conf")" "$REPO/skel/ssh/config.d/box.conf"
run --import
check "an ssh host file is never imported" \
  '[ "$rc" -eq 0 ] && printf "%s\n" "$out" | grep -q "^skip " && [ "$(cat "$REPO/skel/ssh/config.d/box.conf")" = "Host box" ]' "$out"

# A record from before skel/ names dotfiles/alias in another checkout of env.
OLD="$T/old"
mkdir -p "$OLD/lib" "$OLD/dotfiles"
printf '#!/usr/bin/env bash\n' > "$OLD/setup-env.sh"
printf '#!/usr/bin/env bash\n' > "$OLD/env.sh"
printf '# shellcheck shell=bash\n' > "$OLD/lib/common.bash"
printf 'alias a=b\n' > "$REPO/skel/dotfiles/alias"
printf 'alias a=old\n' > "$ALIAS"
rec "$ALIAS" "$(sha "$REPO/skel/dotfiles/alias")" "$OLD/dotfiles/alias"
run --import
check "a pre-skel record imports into skel/dotfiles" \
  '[ "$rc" -eq 0 ] && [ "$(cat "$REPO/skel/dotfiles/alias")" = "alias a=old" ]' "$out"

# No scan patterns: --import refuses.
run_bare() {
  out="$(PATH="/usr/bin:/bin" "$TOOL" "$@" 2>&1)"
  rc=$?
}
printf 'alias a=bare\n' > "$ALIAS"
rec "$ALIAS" "$(sha "$REPO/skel/dotfiles/alias")" "$REPO/skel/dotfiles/alias"
run_bare --import
check "without scan patterns nothing is imported" \
  '[ "$rc" -eq 2 ] && [ "$(cat "$REPO/skel/dotfiles/alias")" = "alias a=old" ]' "$out"

run_bare --not-an-option
check "a bad option exits 2" '[ "$rc" -eq 2 ]' "$out"
run -h >/dev/null
check "help exits 0" '[ "$rc" -eq 0 ]' "$out"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
