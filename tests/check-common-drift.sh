#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/check-common-drift.sh
# Description: Fail when env's copies drift from the ones in good-utils
# -----------------------------------------------------------------------------
# good-utils ships a trimmed copy of lib/common.bash that holds a subset of its
# functions. This compares every function that is in both files, as text: the
# definition from its first line to its closing brace, spacing and comments
# inside it included. Comments above a function and code outside functions are
# not compared. Neither file is sourced to be compared, so nothing fetched from
# good-utils is ever run.
#
# The files listed under whole_files are copies with nothing of env's own in
# them, so they are compared byte for byte.
#
# Settings are in tests/common-drift.yaml: where good-utils is, which functions
# may differ on purpose, and how many functions must be in both files.
#
# Where the good-utils copy comes from, first match wins:
#   GOOD_UTILS_DIR=PATH  a local checkout, read as it is on disk (no fetch)
#   otherwise            a shallow clone of upstream.repo_url at upstream.ref,
#                        into a temp directory. A public repo: no token.
# A checkout beside this one is never picked up by itself: it may be behind, or
# on another branch.
#
# Usage: tests/check-common-drift.sh                          # clone and compare
#        GOOD_UTILS_DIR=../good-utils tests/check-common-drift.sh
# Exit:  0 in step
#        1 a shared function or whole file differs, an allow_differ entry is
#          stale, or fewer than min_shared functions are in both files
#        2 it could not compare: bad settings, no good-utils copy, or a file it
#          cannot split into functions
#
# Failure modes and recovery:
#   - drift (1)        -> make the two functions identical, with a pull request
#                         in whichever repo is behind, or add the name to
#                         allow_differ with its reason. CI compares with
#                         good-utils at upstream.ref, so a change to a shared
#                         function merges there first; then re-run env's job.
#   - clone fails (2)  -> network or GitHub: re-run, or with no network set
#                         GOOD_UTILS_DIR to a checkout.
# It changes nothing outside its temp directory, which is removed on exit, so an
# interrupted run leaves nothing to clean up and re-running is free.
# -----------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# As in the other tests: never let an exported BU point at a different checkout.
export BU="$REPO"
CONF="$REPO/tests/common-drift.yaml"

# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/yaml-subset.bash
source "$REPO/lib/yaml-subset.bash"

# cannot MESSAGE: the comparison did not happen, which is not the same as drift.
cannot() { echo "CANNOT   $*" >&2; exit 2; }

# ---- Settings ---------------------------------------------------------------
flat="$(yaml_subset_parse "$CONF" 1)" || cannot "$CONF is not readable as settings"

# A mistyped key must not be read as an absent one.
while IFS=$'\t' read -r key _; do
    case "$key" in
        upstream.repo_url|upstream.ref|upstream.file|'allow_differ[]'|'whole_files[]'|min_shared) ;;
        *) cannot "$CONF: unknown key '$key'" ;;
    esac
done <<< "$flat"

# conf_get KEY: its value, or one line per item for a list.
conf_get() { printf '%s\n' "$flat" | awk -F'\t' -v k="$1" '$1 == k { print $2 }'; }

repo_url="$(conf_get upstream.repo_url)"
ref="$(conf_get upstream.ref)"
file="$(conf_get upstream.file)"
min_shared="$(conf_get min_shared)"
allow=" $(conf_get 'allow_differ[]' | tr '\n' ' ') "
[ -n "$repo_url" ] && [ -n "$ref" ] && [ -n "$file" ] \
    || cannot "$CONF needs upstream.repo_url, upstream.ref and upstream.file"
case "$min_shared" in
    ''|*[!0-9]*) cannot "$CONF needs min_shared as a whole number" ;;
esac

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/common-drift.XXXXXX")" || cannot "no temp directory"
trap 'rm -rf "$T"' EXIT

# ---- The two files ----------------------------------------------------------
ours="$REPO/lib/common.bash"
if [ -n "${GOOD_UTILS_DIR:-}" ]; then
    their_root="$GOOD_UTILS_DIR"
    theirs="$GOOD_UTILS_DIR/$file"
    [ -f "$theirs" ] || cannot "no good-utils checkout at GOOD_UTILS_DIR=$GOOD_UTILS_DIR (no $file there)"
    echo "good-utils: the checkout at $GOOD_UTILS_DIR"
else
    GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --branch "$ref" "$repo_url" "$T/good-utils" \
        || cannot "could not clone $repo_url at $ref. Re-run with a network, or set GOOD_UTILS_DIR to a checkout of it."
    their_root="$T/good-utils"
    theirs="$T/good-utils/$file"
    [ -f "$theirs" ] || cannot "$repo_url at $ref has no $file"
    echo "good-utils: $repo_url at $ref, commit $(git -C "$T/good-utils" rev-parse --short HEAD)"
fi

# ---- Functions --------------------------------------------------------------
# functions FILE: "name<TAB>line" for every line of every function in FILE. A
# one-line function ends where it starts; any other ends at the first "}" at the
# indentation of its first line. Here-documents are stepped over, so a "}" or a
# function written out by one is not taken for code. Fails when the file ends
# inside a function or a here-document, so a parse it got wrong is never a pass.
functions() {
    awk '
        heredoc != "" {
            if (name != "") print name "\t" $0
            line = $0
            sub(/^\t+/, "", line)
            if (line == heredoc) heredoc = ""
            next
        }
        name == "" && /^[ \t]*(function[ \t]+[A-Za-z_][A-Za-z0-9_:-]*|[A-Za-z_][A-Za-z0-9_:-]*[ \t]*\(\))/ {
            match($0, /^[ \t]*/)
            indent = substr($0, 1, RLENGTH)
            name = $0
            sub(/^[ \t]*(function[ \t]+)?/, "", name)
            sub(/[^A-Za-z0-9_:-].*$/, "", name)
            print name "\t" $0
            if ($0 ~ /;[ \t]*\}[ \t]*(#.*)?$/) name = ""
            else opened = 1
        }
        name != "" && !opened {
            print name "\t" $0
            if ($0 ~ ("^" indent "\\}([ \t;&|<>].*)?$")) name = ""
        }
        { opened = 0 }
        !/^[ \t]*#/ && match($0, /(^|[^<])<<-?[ \t]*[\\"\047]?[A-Za-z_][A-Za-z0-9_]*/) {
            heredoc = substr($0, RSTART, RLENGTH)
            sub(/^.*<<-?[ \t]*[\\"\047]?/, "", heredoc)
        }
        END { if (name != "" || heredoc != "") exit 1 }
    ' "$1"
}

# fn_text LIST NAME: the text of NAME out of a functions() list.
fn_text() { awk -F'\t' -v n="$2" '$1 == n { sub(/^[^\t]*\t/, ""); print }' "$1"; }

functions "$ours"   > "$T/ours"   || cannot "lib/common.bash: a function or here-document never ends"
functions "$theirs" > "$T/theirs" || cannot "good-utils $file: a function or here-document never ends"
cut -f1 "$T/ours"   | LC_ALL=C sort -u > "$T/ours.names"
cut -f1 "$T/theirs" | LC_ALL=C sort -u > "$T/theirs.names"
shared=" $(LC_ALL=C comm -12 "$T/ours.names" "$T/theirs.names" | tr '\n' ' ') "

# ---- Compare ----------------------------------------------------------------
rc=0
count=0
for fn in $shared; do
    count=$((count + 1))
    fn_text "$T/ours" "$fn" > "$T/a"
    fn_text "$T/theirs" "$fn" > "$T/b"
    case "$allow" in *" $fn "*) allowed=1 ;; *) allowed=0 ;; esac
    if cmp -s "$T/a" "$T/b"; then
        if [ "$allowed" -eq 1 ]; then
            echo "STALE    $fn is in allow_differ but no longer differs: remove it"; rc=1
        else
            echo "same     $fn"
        fi
    elif [ "$allowed" -eq 1 ]; then
        echo "allowed  $fn differs, as allow_differ says"
    else
        echo "DRIFT    $fn differs (< env lib/common.bash, > good-utils $file):"
        diff "$T/a" "$T/b" | sed 's/^/           /'; rc=1
    fi
done

for fn in $allow; do
    case "$shared" in
        *" $fn "*) ;;
        *) echo "STALE    $fn is in allow_differ but is not in both files: remove it"; rc=1 ;;
    esac
done

LC_ALL=C comm -13 "$T/ours.names" "$T/theirs.names" | sed 's/^/note     only in good-utils, not compared: /'

for whole in $(conf_get 'whole_files[]'); do
    [ -f "$REPO/$whole" ]       || cannot "$CONF: whole_files names $whole, which env does not have"
    [ -f "$their_root/$whole" ] || cannot "good-utils has no $whole"
    if cmp -s "$REPO/$whole" "$their_root/$whole"; then
        echo "same     $whole"
    else
        echo "DRIFT    $whole differs (< env, > good-utils):"
        diff "$REPO/$whole" "$their_root/$whole" | sed 's/^/           /'; rc=1
    fi
done

if [ "$count" -lt "$min_shared" ]; then
    echo "MISSING  $count function(s) are in both files; min_shared is $min_shared"; rc=1
fi

if [ "$rc" -eq 0 ]; then
    echo "env is in step with good-utils ($count shared functions)"
else
    echo "See 'Failure modes and recovery' at the top of tests/check-common-drift.sh."
fi
exit "$rc"
