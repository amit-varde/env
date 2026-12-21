# =============================================================================
# File: lib/init-bckup.bash
# Description: Timestamped tar backup of files in the current directory
# =============================================================================
# bckup <label> <path>... -> backup-<label>-<ts>.tar.gz
# A function, not an alias: an alias cannot take positional parameters.
#
# USAGE: sourced by env.sh
# =============================================================================

bckup() {
    local out
    if [ "$#" -lt 2 ]; then
        echo "usage: bckup <label> <path>..." >&2
        return 2
    fi
    out="backup-$1-$(date +%Y-%m-%d-%H-%M-%S).tar.gz"
    shift
    tar -czf "$out" "$@"
}
