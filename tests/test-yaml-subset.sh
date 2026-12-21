#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-yaml-subset.sh
# Description: lib/yaml-subset.bash reads its two subsets exactly, and refuses
#              every line outside them instead of skipping it.
# -----------------------------------------------------------------------------
# The parser has one switch, ALLOW_LISTS. Off, it refuses lists; on, it reads
# them. Both halves are checked, and in each every line outside the subset is a
# refusal, not an empty value: a setting read as empty because of a typo is the
# failure it exists to prevent.
#
# env's own settings files are parsed too, so a change to one of them that
# leaves the subset fails here. What config/branchset_rules.yaml must SAY is
# tests/test-ruleset.sh's job.
#
# Runs in a throwaway folder with no network.
#
# Usage: tests/test-yaml-subset.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/yaml-subset-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" SETUP_ENV_LOG="$T/setup-env.log"
mkdir -p "$HOME"

# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/yaml-subset.bash
source "$REPO/lib/yaml-subset.bash"

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}

# conf TEXT -> write TEXT to a fresh file and echo its path
n=0
conf() {
  n=$((n + 1))
  local f="$T/conf-$n.yaml"
  printf '%s\n' "$1" > "$f"
  printf '%s' "$f"
}

# with_lists / no_lists FILE -> the flattened file, or non-zero when refused.
with_lists() { yaml_subset_parse "$1" 1; }
no_lists()   { yaml_subset_parse "$1" 0; }

# refused FILE [ALLOW_LISTS]: true when the parser rejected the file rather
# than reading it. A parser that merely returned empty would leave status 0.
refused() { yaml_subset_parse "$1" "${2:-1}" >/dev/null 2>&1; [ $? -ne 0 ]; }

# flat KEY FILE -> the values of KEY, newline separated (a list gives several)
flat() { with_lists "$2" | awk -F'\t' -v k="$1" '$1 == k { print $2 }'; }

echo "env's own settings files"
check "config/gu.yaml parses with lists on"             'with_lists "$REPO/config/gu.yaml" >/dev/null'
check "config/install.yaml parses with lists off" 'no_lists "$REPO/config/install.yaml" >/dev/null'
check "config/ai-tools.yaml parses with lists off" 'no_lists "$REPO/config/ai-tools.yaml" >/dev/null'
check "config/branchset_rules.yaml parses with lists on" 'with_lists "$REPO/config/branchset_rules.yaml" >/dev/null'
check "tests/common-drift.yaml parses with lists on" 'with_lists "$REPO/tests/common-drift.yaml" >/dev/null'

echo "lists off"
check "a file with no list parses with lists off" '[ "$(no_lists "$(conf "s:
  a: 1")" | cut -f2)" = 1 ]'
check "a list is still refused"         'refused "$(conf "s:
  - one")" 0'
check "a top-level list is still refused" 'refused "$(conf "s:
- one")" 0'
check "an indented valueless key is still refused" \
      'refused "$(conf "s:
  child:")" 0'
check "a second level of nesting is still refused" \
      'refused "$(conf "a:
  b:
    c: 1")" 0'
check "a tab is still refused"          'refused "$(conf "s:
'"$(printf '\t')"'x: 1")" 0'
check "a duplicate key is still refused" 'refused "$(conf "k: 1
k: 2")" 0'
check "an empty value is still refused"  'refused "$(conf "k: \"\"")" 0'
check "an anchor is still refused"       'refused "$(conf "k: &a 1")" 0'
check "a plain scalar still reads"       '[ "$(no_lists "$(conf "k: v")" | cut -f2)" = v ]'

echo "lists on: the new form"
f="$(conf 'top: one
section:
  scalar: two
  items:
    - first
    - second
    - third
  after: three
tail: four')"
check "a list keeps file order"          '[ "$(flat "section.items[]" "$f" | tr "\n" " ")" = "first second third " ]'
check "a scalar beside a list"           '[ "$(flat section.scalar "$f")" = two ]'
check "a key after a list closes it"     '[ "$(flat section.after "$f")" = three ]'
check "a left-margin key after a list"   '[ "$(flat tail "$f")" = four ]'
check "the list key itself holds no scalar" '[ -z "$(flat section.items "$f")" ]'

f="$(conf 'patterns:
  include:
    - ~DEFAULT_BRANCH
    - refs/tags/v*
    - '\''^(feat|fix)/.+'\''
    - "has # a hash"
    - bare   # a trailing comment')"
check "a wildcard list item"             '[ "$(flat "patterns.include[]" "$f" | sed -n 2p)" = "refs/tags/v*" ]'
check "a single-quoted regex item"       '[ "$(flat "patterns.include[]" "$f" | sed -n 3p)" = "^(feat|fix)/.+" ]'
check "a hash inside quotes is kept"     '[ "$(flat "patterns.include[]" "$f" | sed -n 4p)" = "has # a hash" ]'
check "a trailing comment is stripped"   '[ "$(flat "patterns.include[]" "$f" | sed -n 5p)" = bare ]'

f="$(conf 'a:
  empty:
b:
  k: 1')"
check "a list with no items parses"      'with_lists "$f" >/dev/null'
check "a list with no items is empty"    '[ -z "$(flat "a.empty[]" "$f")" ]'
check "a section after an empty list"    '[ "$(flat b.k "$f")" = 1 ]'

f="$(conf 'items:
  - one
  - two')"
check "a left-margin key can open a list" '[ "$(flat "items[]" "$f" | tr "\n" " ")" = "one two " ]'

echo "lists on: everything outside the subset is still refused"
check "a list item with no key above it" 'refused "$(conf "- one")"'
check "a list item after a scalar"       'refused "$(conf "s:
  k: 1
  - one")"'
check "a list item indented too far"     'refused "$(conf "s:
  k:
      - one")"'
check "a list item indented too little"  'refused "$(conf "s:
  k:
  - one")"'
check "an empty list item"               'refused "$(conf "s:
  k:
    -")"'
check "an explicitly empty list item"    'refused "$(conf "s:
  k:
    - \"\"")"'
check "a key used as both scalar and list" \
      'refused "$(conf "s:
  k: 1
  k:
    - one")"'
check "a list key declared twice"        'refused "$(conf "s:
  k:
  k:")"'
check "a scalar after the same name held a list" \
      'refused "$(conf "items:
  - one
items: two")"'
check "a third level of nesting"         'refused "$(conf "a:
  b:
    c: 1")"'
check "a tab"                            'refused "$(conf "s:
'"$(printf '\t')"'x: 1")"'
check "a reopened section"               'refused "$(conf "s:
  a: 1
s:
  b: 2")"'
check "a flow collection"                'refused "$(conf "k: [one, two]")"'
check "an anchor in a list item"         'refused "$(conf "k:
  - &a one")"'
check "an unterminated quote in a list item" \
      'refused "$(conf "k:
  - \"open")"'

echo "a refusal names the file and the line"
f="$(conf 'good: 1
bad:
    - too far')"
msg="$(with_lists "$f" 2>&1 >/dev/null)"
check "the message carries the file and line 3" 'case "$msg" in *"$f:3:"*) true ;; *) false ;; esac'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
