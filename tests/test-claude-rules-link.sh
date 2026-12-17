#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-claude-rules-link.sh
# Description: the optional model routing rule stays OFF unless asked for, the
#              copy in ~/.claude/rules is the on/off switch, skel/claude/rules/ is
#              never tracked, and env-doctor reports each state at the right
#              level.
# -----------------------------------------------------------------------------
# Claude Code auto-loads every .md under ~/.claude/rules, always-on. In the normal
# layout ~/.claude IS this repo's claude/ folder, so a rule committed under
# skel/claude/rules/ would be live for everyone who pulls - the opposite of optional.
# Hence skel/claude/rules-available/ (a name Claude Code knows nothing about) plus a
# copy made only on a yes. The checks that matter most are the negative ones:
# a plain install, and any run that cannot ask, must leave the rule off.
#
# Everything runs against a throwaway clone of THIS working tree, with its own
# HOME. The clone is what makes the result the same whether this test is run from
# the main checkout (as CI does) or from a worktree (as docs/worktree-flow.md
# has a contributor do).
#
# The "yes" path installs the optin entry directly with confirm() stubbed,
# because confirm reads /dev/tty and -y deliberately answers no to a
# default-no question.
#
# Usage: tests/test-claude-rules-link.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2034  # variables are read by the check conditions, which check() evals
set -uo pipefail

SRC_TREE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RULE=model-routing.md

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/claude-rules-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

# A repo built from this working tree, uncommitted changes included, with its own
# .git so ls-files and check-ignore mean something. Nothing of this machine comes
# along: .git and .claude are dropped.
REPO="$T/repo"
mkdir -p "$REPO"
build_repo() {
  cp -R "$SRC_TREE/." "$REPO/" || return 1
  rm -rf "$REPO/.git" "$REPO/.claude" || return 1
  git -C "$REPO" init -q || return 1
  git -C "$REPO" add -A || return 1
  # gpgsign off explicitly: a machine with commit.gpgsign = true in its global
  # config cannot sign inside a sandbox, and this throwaway commit never needs it.
  git -C "$REPO" -c user.name=t -c user.email=t@t -c commit.gpgsign=false \
      commit -q -m "working tree under test"
}
if ! build_repo >/dev/null 2>&1; then
  echo "  FAIL could not build a repo to test"
  echo; echo "0 passed, 1 failed"; exit 1
fi

export BU="$REPO"
export HOME="$T/home" SETUP_ENV_LOG="$T/setup-env.log" SETUP_ENV_MANIFEST="$T/setup-env.manifest"
mkdir -p "$HOME/.claude"
SRC="$REPO/skel/claude/rules-available/$RULE"
LINK="$HOME/.claude/rules/$RULE"

# The Claude section of an env-doctor run, so a warning elsewhere cannot pass or
# fail these checks.
doctor_claude() { bash "$REPO/bin/env-doctor" 2>&1 | sed -n '/Claude Code settings and skills/,/^$/p'; }
# The opt-in, reached the way do_claude reaches it, with the question answered yes.
say_yes() {
  BU="$REPO" bash -c '
    source "$BU/lib/common.bash" >/dev/null 2>&1
    ENV_DIR="$BU"; ENV_LINK_DIR="$BU"
    source "$BU/lib/install-files.bash"
    confirm() { return 0; }
    install_step claude optin
  ' 2>&1
}

echo "the rule as shipped"
check "skel/claude/rules-available/$RULE exists" '[ -f "$SRC" ]'
check "it is tracked" 'git -C "$REPO" ls-files --error-unmatch "skel/claude/rules-available/$RULE" >/dev/null 2>&1'
# No paths: frontmatter, or Claude Code would load it only for matching files
# instead of always-on, which is the whole point of a routing rule.
check "no paths: frontmatter (so it is always-on once linked)" '! grep -q "^paths:" "$SRC"'
check "nothing is tracked under skel/claude/rules/" '[ -z "$(git -C "$REPO" ls-files skel/claude/rules/)" ]'
check "a link at skel/claude/rules/$RULE would be git-ignored" 'git -C "$REPO" check-ignore -q "skel/claude/rules/$RULE"'

echo "a plain install leaves it off"
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"; rc=$?
check "setup-env.sh exits 0" '[ "$rc" -eq 0 ]'
# -y and a missing terminal both answer no to a default-no question, so neither
# an unattended run nor CI can turn this on by accident.
check "no rule link after -y" '[ ! -e "$LINK" ] && [ ! -L "$LINK" ]'
check "it says how to turn it on" 'contains "$out" "Model routing rule left off"'
out="$(doctor_claude)"
check "env-doctor reports it off as ok, not a warning" 'printf "%s\n" "$out" | grep -q "ok.*model routing rule off (optional, the default)"'
check "no warn or FAIL about the rule" '! printf "%s\n" "$out" | grep -E "warn|FAIL" | grep -q "model routing rule"'

echo "turning it on"
out="$(say_yes)"
check "the rule is a copy, not a link" '[ -f "$LINK" ] && [ ! -L "$LINK" ] && cmp -s "$LINK" "$SRC"'
check "the copy is in the change log" 'grep -q "INSTALL $LINK <- $SRC" "$SETUP_ENV_LOG"'
out="$(doctor_claude)"
check "env-doctor reports it on" 'contains "$out" "model routing rule on"'
check "still no warn or FAIL about the rule" '! printf "%s\n" "$out" | grep -E "warn|FAIL" | grep -q "model routing rule"'

echo "re-running changes nothing"
out="$(say_yes)"
check "the second run says it is up to date" 'contains "$out" "$LINK is up to date"'
check "exactly one entry in ~/.claude/rules" '[ "$(find "$HOME/.claude/rules" -maxdepth 1 ! -path "$HOME/.claude/rules" | wc -l | tr -d " ")" = 1 ]'
check "nothing named *.bak-* was left behind" '[ -z "$(find "$HOME/.claude/rules" -maxdepth 1 -name "*.bak-*" 2>/dev/null)" ]'
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "a later -y install keeps it on and does not re-ask" 'cmp -s "$LINK" "$SRC" && contains "$out" "$LINK is up to date"'

echo "the repo's rule changes"
cp "$SRC" "$T/rule.orig"
echo "newer line" >> "$SRC"
out="$(doctor_claude)"
check "env-doctor says the copy is older" 'printf "%s\n" "$out" | grep -q "warn.*model routing rule is older"'
bash "$REPO/setup-env.sh" -y --only claude </dev/null >/dev/null 2>&1
check "setup updates the unedited copy" 'cmp -s "$LINK" "$SRC"'
cp "$T/rule.orig" "$SRC"
bash "$REPO/setup-env.sh" -y --only claude </dev/null >/dev/null 2>&1

echo "turning it off"
rm "$LINK"
out="$(doctor_claude)"
check "env-doctor reports it off again" 'contains "$out" "model routing rule off (optional, the default)"'
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "-y does not put it back" '[ ! -e "$LINK" ]'

echo "states worth a warning"
ln -sfn "$T/not-the-repo.md" "$LINK"
out="$(doctor_claude)"
check "a dangling link warns, with the fix" 'printf "%s\n" "$out" | grep -q "warn.*dangling model routing rule link"'
echo other > "$T/not-the-repo.md"
out="$(doctor_claude)"
check "a link to something else warns" 'printf "%s\n" "$out" | grep -q "warn.*links somewhere else"'
ln -sfn "$SRC" "$LINK"
out="$(doctor_claude)"
check "a link into the checkout (older setup) warns" 'printf "%s\n" "$out" | grep -q "warn.*link into the env checkout"'
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "and setup turns it into a copy, still on" '[ -f "$LINK" ] && [ ! -L "$LINK" ] && cmp -s "$LINK" "$SRC"'
rm "$LINK"; rm -f "$HOME/.config/env/installed.tsv"; echo "my own rule" > "$LINK"
out="$(doctor_claude)"
check "a rule of your own reads as on" 'contains "$out" "model routing rule on (your own"'
out="$(say_yes)"
check "setup leaves your own rule alone" '[ "$(cat "$LINK")" = "my own rule" ] && contains "$out" "left alone"'
rm "$LINK"

echo "a link into a worktree"
# A rule linked from a worktree dangles the moment that worktree is removed, so
# env-doctor must FAIL on it like it does for skills.
WT="$REPO/.claude/worktrees/wt-test"
if git -C "$REPO" worktree add -q -b wt-test "$WT" HEAD >/dev/null 2>&1; then
  mkdir -p "$HOME/.claude/rules"
  ln -sfn "$WT/skel/claude/rules-available/$RULE" "$LINK"
  out="$(bash "$REPO/bin/env-doctor" 2>&1)"; rc=$?
  check "it is a FAIL with the fix" 'printf "%s\n" "$out" | grep -q "FAIL.*temporary git worktree.*setup-env.sh --only claude"'
  check "env-doctor exits 1 on it" '[ "$rc" -eq 1 ]'
  rm -f "$LINK"
  git -C "$REPO" worktree remove --force "$WT" >/dev/null 2>&1
else
  echo "  FAIL could not add a worktree to test"; fail=$((fail + 1))
fi

echo "subagent default model"
out="$(doctor_claude)"
check "unset reads as ok, not a warning" 'printf "%s\n" "$out" | grep -q "ok.*no subagent default model"'
printf '{\n  "env": { "CLAUDE_CODE_SUBAGENT_MODEL": "haiku" }\n}\n' > "$HOME/.claude/settings.local.json"
out="$(doctor_claude)"
check "settings.local.json is read, and named as the source" 'contains "$out" "subagent default model: haiku" && contains "$out" "via settings.local.json"'
out="$(CLAUDE_CODE_SUBAGENT_MODEL=sonnet bash "$REPO/bin/env-doctor" 2>&1 | sed -n '/Claude Code settings and skills/,/^$/p')"
check "the shell wins over the file, and says so" 'contains "$out" "subagent default model: sonnet" && contains "$out" "via shell"'
printf 'not json\n' > "$HOME/.claude/settings.local.json"
out="$(doctor_claude)"
check "unreadable settings.local.json does not break the check" 'printf "%s\n" "$out" | grep -q "subagent default model"'
rm "$HOME/.claude/settings.local.json"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
