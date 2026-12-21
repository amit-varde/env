# =============================================================================
# File: lib/init-gu-update.bash
# Description: Fast-forward every repo under $WORK that can take it
# =============================================================================
# gu-update-all [-n|--dry-run] [-y|--yes]: update every repo under $WORK.
# A function because `gu update` takes one repo at a time. It fetches and plans
# them all with `gu ws`, then runs `gu update` only where that is a plain
# fast-forward; everything else is listed and left alone (/gu-git-update-all walks
# through those). It never forces, stashes, resets or pushes. If it is stopped
# part way, run it again: repos already updated are skipped.
# Exit: 0 nothing left to do, or you answered no; 1 bad option, gu failed, or
# it could not ask (nothing changed); 2 some repos still need attention.
#
# USAGE: sourced by env.sh
# =============================================================================

gu-update-all() {
    local dry=0 yes=0 rc=0 plan='' todo='' other='' name='' bucket='' depth='' action='' answer=''
    while [ $# -gt 0 ]; do
        case "$1" in
            -n|--dry-run) dry=1 ;;
            -y|--yes) yes=1 ;;
            *) echo "usage: gu-update-all [-n|--dry-run] [-y|--yes]" >&2; return 1 ;;
        esac
        shift
    done
    command -v gu >/dev/null 2>&1 || { echo "gu not found. Install it: env-install gu" >&2; return 1; }
    plan="$(gu ws --all-repos --fetch --plan)" || return 1
    # Repo rows end in |bucket|depth; submodule rows are indented and skipped.
    todo="$(printf '%s\n' "$plan" | awk -F'|' 'NR > 1 && !/^ / && ($13 == "FF" || $13 == "DEFAULT") { print $1 "|" $13 "|" $14 }')"
    other="$(printf '%s\n' "$plan" | awk -F'|' 'NR > 1 && !/^ / && $13 != "FF" && $13 != "DEFAULT" && $13 != "CURRENT" { print "  " $1 " (" $13 ($12 == "" ? "" : ": " $12) ")" }')"
    if [ -n "$other" ]; then
        printf 'Left alone (see /gu-git-update-all):\n%s\n' "$other"
        rc=2
    fi
    [ -n "$todo" ] || { echo "Nothing to fast-forward."; return "$rc"; }
    echo "To fast-forward:"
    printf '%s\n' "$todo" | awk -F'|' '{ print "  " $1 ($2 == "DEFAULT" ? " (default branch)" : "") }'
    [ "$dry" -eq 0 ] || return "$rc"
    if [ "$yes" -eq 0 ]; then
        [ -t 0 ] || { echo "Not a terminal, so cannot ask; nothing changed. Use -y." >&2; return 1; }
        printf 'Update these? [y/N] '
        read -r answer
        case "$answer" in y|Y|yes) ;; *) echo "Nothing changed."; return 0 ;; esac
    fi
    while IFS='|' read -r name bucket depth; do
        [ -n "$name" ] || continue
        case "$bucket" in FF) action=--ff ;; *) action=--default ;; esac
        gu update "$action" "$name" --recursive "${depth:-0}" </dev/null || rc=2
    done <<EOF
$todo
EOF
    return "$rc"
}
