#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-release-manifest.sh
# Description: release_utility_create_release.yaml lists every file the
#              create_release.sh package needs, and the tarball built from it
#              holds exactly those files.
# -----------------------------------------------------------------------------
# The manifest is the written-down boundary of create_release.sh as its own
# package. It is not read by create_release.sh yet, so nothing else notices
# when the script grows a library the list forgot. This test does:
#
#   1. Every listed file exists and is tracked by git, with no duplicates.
#   2. Every file the listed scripts and tests `source`, or reach through
#      $_REL_DIR/, $REPO/ or $BU/, is also listed - or is on the exception
#      list below, where each entry says why it is outside.
#   3. A tarball built from the manifest with release_tarball_build holds
#      exactly the listed files, even when the tree it is cut from holds more.
#
# The check that finds missing files (2) is itself tested: it must report a
# library that is dropped from the list, and nothing for the real list.
#
# Usage: tests/test-release-manifest.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$REPO/release_utility_create_release.yaml"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/release-manifest-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" SETUP_ENV_LOG="$T/setup-env.log"
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
git config --global user.name  "env tests"
git config --global user.email "tests@env.invalid"   # env-scan:ignore - .invalid is reserved and unroutable
git config --global init.defaultBranch main

# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/yaml-subset.bash
source "$REPO/lib/yaml-subset.bash"
# shellcheck source=lib/release-tarball.bash
source "$REPO/lib/release-tarball.bash"

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; [ -n "${3:-}" ] && echo "       $3"; fail=$((fail + 1)); fi
}

# EXCEPTIONS: paths the listed files reach that the package does NOT carry.
# Two kinds, kept apart so the recorded gap cannot hide among the choices.
#
# Left out on purpose (see the manifest header):
#   env.conf                          ENV_REPO and ENV_BRANCH can come from the environment
#   bin/gu                            the README gate warns and skips without it
#   tests/check-helper-drift.sh       guards for this repo only
#   tests/test-shell-files.sh         guards for this repo only
#
# The recorded gap: the listed tests reach these, so the package is not yet
# self-contained. Splitting those checks out is packaging work still to do.
#   .github/workflows/ci.yml          test-release-conf.sh reads the workflow
#   claude/skills/gu-common/cmd/release.sh   test-release-notes.sh
#   bin/pin-env-repo.sh               test-release-tag.sh
#   lib/gh-conf.bash                  test-yaml-subset.sh
#   gh/branchset_rules.yaml, gh/pr_templates.yaml   test-yaml-subset.sh (gh/*.yaml)
EXCEPTIONS="
env.conf
bin/gu
tests/check-helper-drift.sh
tests/test-shell-files.sh
.github/workflows/ci.yml
claude/skills/gu-common/cmd/release.sh
bin/pin-env-repo.sh
lib/gh-conf.bash
gh/branchset_rules.yaml
gh/pr_templates.yaml
"

# listed_files MANIFEST -> one path per line, in file order
listed_files() {
  yaml_subset_parse "$1" 1 | awk -F'\t' '$1 == "release_files[]" { print $2 }'
}

# is_code FILE -> true for the files whose references are read: shell scripts
# and libraries. The yaml, markdown and LICENSE entries hold no code.
is_code() {
  case "$1" in
    *.sh|*.bash|bin/env-scan) return 0 ;;
  esac
  return 1
}

# TRACKED: every tracked path of the real repo, for the bare-name lookup below
TRACKED="$(git -C "$REPO" ls-files)"

# references FILE -> repo-relative paths FILE names through $_REL_DIR/, $REPO/
# or $BU/, then, for `source` lines, the *.bash files by bare name (the
# dirname-relative forms in lib/). Comment lines are skipped. Only an existing
# file counts: a directory (tests, gh/) or an output that is not there yet
# (dist) is not something to package, and the sentence-ending dot is dropped.
references() {
  local f="$1" ref
  grep -vE '^[[:space:]]*#' "$REPO/$f" \
    | grep -oE '\$\{?(_REL_DIR|REPO|BU)\}?/[A-Za-z0-9_./-]+' \
    | sed -E 's|^\$\{?[A-Za-z_]+\}?/||; s|[./]+$||' \
    | sort -u \
    | while IFS= read -r ref; do
        # .git is the checkout the script runs in, never a packaged file. It is
        # a directory in a clone but a plain file in a linked worktree, so the
        # -f test alone would report it in one and not the other.
        [ "$ref" = .git ] && continue
        [ -n "$ref" ] && [ -f "$REPO/$ref" ] && printf '%s\n' "$ref"
      done
  grep -vE '^[[:space:]]*#' "$REPO/$f" \
    | grep -E '(^|[[:space:];])(source|\.)[[:space:]]' \
    | grep -oE '[A-Za-z0-9_-]+\.bash' \
    | sort -u \
    | while IFS= read -r ref; do
        # A bare name names the one tracked file with that basename.
        printf '%s\n' "$TRACKED" | grep -E "(^|/)$ref\$"
      done
}

# missing_from LISTFILE -> every referenced path that is neither listed nor an
# exception, as "referencing-file<TAB>path"
missing_from() {
  local listfile="$1" f ref
  while IFS= read -r f; do
    is_code "$f" || continue
    [ -f "$REPO/$f" ] || continue
    while IFS= read -r ref; do
      [ -n "$ref" ] || continue
      grep -qxF -- "$ref" "$listfile" && continue
      printf '%s\n' "$EXCEPTIONS" | grep -qxF -- "$ref" && continue
      printf '%s\t%s\n' "$f" "$ref"
    done < <(references "$f")
  done < "$listfile"
}

echo "the manifest file"
check "it exists"                       '[ -f "$MANIFEST" ]'
parsed="$(yaml_subset_parse "$MANIFEST" 1 2>&1)"; rc=$?
check "it parses with the list-enabled subset" '[ "$rc" -eq 0 ]' "$parsed"
# has_kv KEY VALUE -> true when the parsed manifest holds that pair
has_kv() { printf '%s\n' "$parsed" | awk -F'\t' -v k="$1" -v v="$2" '$1 == k && $2 == v { f = 1 } END { exit !f }'; }
check "the tag prefix is create-release-v" 'has_kv release_schema.tag_prefix create-release-v'
check "X is 0, Y and Z are auto" 'has_kv release_schema.X 0 && has_kv release_schema.Y auto && has_kv release_schema.Z auto'
listed_files "$MANIFEST" > "$T/listed"
check "it lists files"                  '[ -s "$T/listed" ]'
check "no file is listed twice"         '[ -z "$(sort "$T/listed" | uniq -d)" ]'
check "the manifest lists itself"       'grep -qxF release_utility_create_release.yaml "$T/listed"'
check "the script is listed"            'grep -qxF create_release.sh "$T/listed"'
check "this test is listed"             'grep -qxF tests/test-release-manifest.sh "$T/listed"'

echo "every listed file exists and is tracked"
untracked=""
while IFS= read -r f; do
  [ -f "$REPO/$f" ] || { untracked="$untracked $f(missing)"; continue; }
  git -C "$REPO" ls-files --error-unmatch -- "$f" >/dev/null 2>&1 || untracked="$untracked $f(untracked)"
done < "$T/listed"
check "all $(wc -l < "$T/listed" | tr -d ' ') listed files exist and are tracked" '[ -z "$untracked" ]' "problems:$untracked"
check "no exception is also listed (it would not be an exception)" \
      '[ -z "$(printf "%s\n" "$EXCEPTIONS" | grep -v "^$" | sort | comm -12 - <(sort "$T/listed"))" ]'
check "every exception is a tracked file" \
      '[ -z "$(printf "%s\n" "$EXCEPTIONS" | grep -v "^$" | while IFS= read -r e; do git -C "$REPO" ls-files --error-unmatch -- "$e" >/dev/null 2>&1 || printf "%s " "$e"; done)" ]'

echo "everything the listed files load is listed"
# contains_line REPORT PATH -> true when PATH is the second column of a report row
contains_line() { printf '%s\n' "$1" | awk -F'\t' -v p="$2" '$2 == p { f = 1 } END { exit !f }'; }
gaps="$(missing_from "$T/listed")"
check "no listed script or test reaches a file outside the list" '[ -z "$gaps" ]' \
      "reached but not listed (add to release_files, or to EXCEPTIONS with a reason):
$(printf '%s\n' "$gaps" | sed 's/^/         /')"
# Captured first: grep -q closing the pipe early would fail it under pipefail.
refs_script="$(references create_release.sh)"
refs_conf="$(references lib/release-conf.bash)"
check "the scan finds what create_release.sh sources (it is not vacuous)" \
      'printf "%s\n" "$refs_script" | grep -qx lib/release-tarball.bash'
check "and what a library sources by a dirname-relative name" \
      'printf "%s\n" "$refs_conf" | grep -qx lib/yaml-subset.bash'

# The check must fail when the list is incomplete: drop one library, and one
# reached only through a bare-name source line, and expect both to be named.
grep -vxF -e lib/release-tag.bash -e lib/yaml-subset.bash "$T/listed" > "$T/short"
short_gaps="$(missing_from "$T/short")"
check "a library dropped from the list is reported"  'contains_line "$short_gaps" lib/release-tag.bash'
check "a bare-name sourced library dropped from the list is reported" 'contains_line "$short_gaps" lib/yaml-subset.bash'
# A new library the script sources but nobody listed is the case PR B creates
# (lib/release-git.bash): simulate it with a scratch copy of the script.
mkdir -p "$T/fake/lib"
: > "$T/fake/lib/release-newlib.bash"
printf 'source "$_REL_DIR/lib/release-newlib.bash"\n' > "$T/fake/create_release.sh"
printf 'create_release.sh\n' > "$T/fake.list"
check "an unlisted new library is reported" \
      'contains_line "$( REPO="$T/fake"; missing_from "$T/fake.list" )" lib/release-newlib.bash'

echo "the tarball built from the manifest"
# A scratch repo holding every tracked file as it is in the working tree, so
# the archive has plenty to leave out. Tagged, then built the way
# create_release.sh builds it, with the manifest as the path list.
SCRATCH="$T/scratch"
mkdir -p "$SCRATCH"
( cd "$REPO" && git ls-files -z | xargs -0 tar -cf - ) | tar -xf - -C "$SCRATCH" 2>/dev/null
(
  cd "$SCRATCH" || exit 1
  git init -q . && git add -A && git commit -q -m "tree" && git tag -a create-release-v0.0.1 -m "create-release-v0.0.1"
) || { echo "could not build the scratch repo" >&2; exit 1; }
PATHS=()
while IFS= read -r f; do PATHS+=("$f"); done < "$T/listed"
out="$( cd "$SCRATCH" && release_tarball_build create-release-v0.0.1 pkg-0.0.1 "$T/dist" "${PATHS[@]}" 2>&1 )"; rc=$?
check "release_tarball_build accepts the manifest as its path list" '[ "$rc" -eq 0 ]' "$out"
tar -tzf "$T/dist/pkg-0.0.1.tar.gz" 2>/dev/null | sed -e 's|^pkg-0.0.1/||' | grep -v '/$' | grep -v '^$' | sort > "$T/in-tar"
sort "$T/listed" > "$T/listed-sorted"
check "it holds exactly the listed files" 'diff "$T/listed-sorted" "$T/in-tar" >/dev/null' "$(diff "$T/listed-sorted" "$T/in-tar" | head -10)"
check "and it is smaller than the whole tree (the list really selects)" \
      '[ "$(git -C "$SCRATCH" ls-tree -r --name-only create-release-v0.0.1 | wc -l)" -gt "$(wc -l < "$T/in-tar")" ]'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
