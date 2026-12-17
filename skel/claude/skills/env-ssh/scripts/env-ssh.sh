#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env-ssh/scripts/env-ssh.sh
# Description: Keep ~/.ssh in step with an env repo's ssh/ folder
# -----------------------------------------------------------------------------
# Usage: env-ssh.sh <command> [args] [--apply]
#
# Commands (all change-making ones are a dry run unless --apply is given):
#   paths                          Print the resolved paths
#   perms                          Check ~/.ssh ownership and modes; --apply chmods
#                                  what is wrong (exit 3 = issues found, dry run)
#   status                         Read-only report: copies, Includes, keys
#   install-config [--force]       Copy $REPO_SSH/config to $SSH_HOME/config, or to
#                                  $SSH_HOME/config.env beside a config of your own
#                                  (which then Includes it), and make
#                                  $SSH_HOME/config.d a real folder. --force
#                                  replaces an edited copy (backup kept).
#                                  link-config is the old name for this
#   install-conf-d                 Only the config.d part (old name: link-conf-d)
#   export-keys [name.pub ...]     Copy public keys to $ENV_DIR/skel/ssh/pubkeys/ by
#                                  running scripts/export-ssh-pub.sh. Copies; it
#                                  never moves a key and never links one
#   release-keys [name.pub ...]    Undo the removed adopt-keys: turn a $SSH_HOME
#                                  *.pub that links into $REPO_SSH back into a
#                                  regular file at mode 644
#   user-conf --user U --key K [--hosts "PATTERNS"] [--force]
#                                  Write $SSH_HOME/config.d/local.conf
#   verify [host ...]              ssh -G summary per host; flags missing keys
#   test <host>                    Non-interactive login test (BatchMode, 8s)
#   cleanup [--keep N] [--delete]  Archive (or delete) old *.bak*/*.old and
#                                  known_hosts.* files, keeping the newest N
#                                  of each; archive is $SSH_HOME/.env-ssh-archive/
#
# Paths (override with environment variables):
#   ENV_DIR   $ENV_SSH_ENV_DIR, else $BU, else the repo holding this skill
#             (if it has env.sh), else the repo setup copied this skill from,
#             else ~/work/env
#   SSH_HOME  $ENV_SSH_SSH_HOME, else ~/.ssh
#   REPO_SSH  $ENV_DIR/skel/ssh      (shared config is $REPO_SSH/config, one file per
#                                published host in $REPO_SSH/config.d/)
#
# Nothing in $SSH_HOME links into the repo: ~/.ssh keeps working when the
# checkout moves. Every replaced file is first copied to <file>.bak-<timestamp>.
# Private keys are never moved, copied or read.
#
# adopt-keys is gone. It moved ~/.ssh/*.pub into $ADOPT_DIR and linked them back,
# but $REPO_SSH/*.pub is git-ignored, so the keys never travelled with the repo,
# and since skel/ssh/pubkeys/ became the one export location nothing reads them. What
# it left behind was a ~/.ssh that breaks when the checkout moves. Exported keys
# now go through export-keys; release-keys undoes an old adopt-keys.
# -----------------------------------------------------------------------------

set -uo pipefail

APPLY=0
ARGS=()
for a in "$@"; do
    if [ "$a" = "--apply" ]; then APPLY=1; else ARGS+=("$a"); fi
done
set -- "${ARGS[@]+"${ARGS[@]}"}"

# ---- Resolve paths -----------------------------------------------------------
_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
_guess="$(cd "$_script_dir/../../../../.." 2>/dev/null && pwd -P)"   # <repo>/skel/claude/skills/env-ssh/scripts
# The installed skill is a copy under ~/.claude, so the folders above it are not
# the repo. setup recorded where the copy came from (lib/install-files.bash).
_state="${ENV_STATE_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/env/installed.tsv}"
_recorded="$(awk -F'\t' 'sub(/(\/skel)?\/claude\/skills\/env-ssh\/scripts\/env-ssh\.sh$/, "", $3) { print $3; exit }' "$_state" 2>/dev/null)"
if   [ -n "${ENV_SSH_ENV_DIR:-}" ]; then ENV_DIR="$ENV_SSH_ENV_DIR"
elif [ -n "${BU:-}" ] && [ -f "$BU/env.sh" ]; then ENV_DIR="$BU"
elif [ -n "$_guess" ] && [ -f "$_guess/env.sh" ]; then ENV_DIR="$_guess"
elif [ -n "$_recorded" ] && [ -f "$_recorded/env.sh" ]; then ENV_DIR="$_recorded"
else ENV_DIR="$HOME/work/env"; fi
SSH_HOME="${ENV_SSH_SSH_HOME:-$HOME/.ssh}"
# skel/ssh, or ssh/ for a repo that layers its own config over env.
REPO_SSH="$ENV_DIR/skel/ssh"
if [ ! -f "$REPO_SSH/config" ] && [ -f "$ENV_DIR/ssh/config" ]; then REPO_SSH="$ENV_DIR/ssh"; fi
# Where adopt-keys put the keys it moved: always the folder from before skel/.
ADOPT_DIR="$ENV_DIR/ssh"
REPO_CFG="$REPO_SSH/config"
CONF_D="$SSH_HOME/config.d"          # the real folder ssh reads
USER_CONF="$CONF_D/local.conf"       # personal User/IdentityFile
STAMP="$(date +%Y%m%d-%H%M%S)"

# The shared helpers and the copy engine come from an env checkout. A repo that
# layers its own ssh/ over env (ENV_SSH_ENV_DIR) does not carry them.
ENGINE=""
for _d in "$ENV_DIR" "${BU:-}" "$_guess" "$_recorded" "$HOME/work/env"; do
    [ -n "$_d" ] && [ -f "$_d/lib/install-files.bash" ] && { ENGINE="$_d"; break; }
done
if [ -n "$ENGINE" ]; then
    # shellcheck source=../../../../../lib/common.bash
    source "$ENGINE/lib/common.bash"
    # A dry run answers every question with its default and changes nothing.
    DRY=$((1 - APPLY))
    [ "$APPLY" -eq 1 ] || ASSUME_YES=1
    ENV_LINK_DIR="$(main_checkout "$ENV_DIR")"
    # shellcheck source=../../../../../lib/install-files.bash
    source "$ENGINE/lib/install-files.bash"
fi

say()  { printf '%s\n' "$*"; }
# run CMD...  -> print it; execute only with --apply
run() {
    if [ "$APPLY" -eq 1 ]; then printf '+ %s\n' "$*"; "$@" || { say "FAILED: $*"; exit 1; }
    else printf 'would run: %s\n' "$*"; fi
}
backup() { if [ -e "$1" ] || [ -L "$1" ]; then run cp -P "$1" "$1.bak-$STAMP"; fi; }
footer() { [ "$APPLY" -eq 1 ] || say "(dry run - re-run with --apply to make these changes)"; }
# file_mode comes from lib/common.bash. A copied script outside the repo still works.
type file_mode >/dev/null 2>&1 || file_mode() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }
# GNU stat first: GNU's -f means "file system" and prints to stdout before failing.
owner_of() { stat -c '%U' "$1" 2>/dev/null || stat -f '%Su' "$1"; }
mtime_of() { { stat -c '' "$1" >/dev/null 2>&1 && date -r "$1" '+%b %e %H:%M'; } 2>/dev/null || stat -f '%Sm' -t '%b %e %H:%M' "$1" 2>/dev/null; }

# Describe what a path is. With a repo file as $2, say how the copy compares.
describe() {
    local p="$1" t
    if [ -n "${2:-}" ] && [ -n "$ENGINE" ] && [ -f "$2" ]; then
        case "$(install_state "$2" "$p")" in
            missing) echo "missing" ;;
            current) echo "copy of the repo's, up to date" ;;
            stale)   echo "copy of the repo's, older than it (see: install-config)" ;;
            edited)  echo "copy of the repo's, edited here" ;;
            own|foreign) echo "a file of its own, differs from the repo's" ;;
            link)    echo "link into the repo, old layout (see: install-config) -> $(readlink "$p")" ;;
            foreign-link) echo "link elsewhere -> $(readlink "$p")" ;;
            folder)  echo "a folder" ;;
        esac
        return
    fi
    if [ -L "$p" ]; then
        t="$(readlink "$p")"
        if [ ! -e "$p" ]; then echo "BROKEN link -> $t"
        else case "$t" in "$REPO_SSH"/*|"$ADOPT_DIR"/*) echo "linked to repo ($t)";; *) echo "link elsewhere -> $t";; esac; fi
    elif [ -f "$p" ]; then echo "regular file"
    elif [ -d "$p" ]; then echo "a folder"
    elif [ -e "$p" ]; then echo "exists (not a file)"
    else echo "missing"; fi
}

pub_keys() {   # names of *.pub in SSH_HOME (files or links)
    local f
    for f in "$SSH_HOME"/*.pub; do [ -e "$f" ] || [ -L "$f" ] || continue; basename "$f"; done
}

cmd_paths() {
    say "ENV_DIR   $ENV_DIR"
    say "REPO_SSH  $REPO_SSH"
    say "REPO_CFG  $REPO_CFG"
    say "SSH_HOME  $SSH_HOME"
    say "CONF_D    $CONF_D"
    say "USER_CONF $USER_CONF"
}

# Include arguments of an ssh config file, in the order ssh reads them.
includes() {
    [ -f "$1" ] || return 0
    awk 'tolower($1)=="include"{for(i=2;i<=NF;i++) print $i}' "$1"
}
# Where an Include argument points: relative paths are under SSH_HOME.
include_path() {
    case "$1" in
        /*) echo "$1" ;;
        "~/.ssh/"*) echo "$SSH_HOME/${1#"~/.ssh/"}" ;;
        "~/"*) echo "$HOME/${1#"~/"}" ;;
        *) echo "$SSH_HOME/$1" ;;
    esac
}

cmd_status() {
    cmd_paths; say ""
    [ -d "$ENV_DIR/.git" ] || say "WARN: $ENV_DIR is not a git repo"
    [ -f "$REPO_CFG" ] && say "repo config: present" || say "repo config: MISSING ($REPO_CFG)"
    say "$SSH_HOME/config: $(describe "$SSH_HOME/config" "$REPO_CFG")"
    if [ -e "$SSH_HOME/config.env" ]; then
        say "$SSH_HOME/config.env: $(describe "$SSH_HOME/config.env" "$REPO_CFG")"
        if grep -qsE '^[[:space:]]*Include[[:space:]]+(~/\.ssh/)?config\.env([[:space:]]|$)' "$SSH_HOME/config"; then
            say "  ($SSH_HOME/config Includes it)"
        else say "  ($SSH_HOME/config does NOT Include it)"; fi
    fi
    if [ -L "$CONF_D" ]; then say "$CONF_D: $(describe "$CONF_D"), should be a real folder (see: install-config)"
    else say "$CONF_D: $(describe "$CONF_D")"; fi
    say ""
    say "Includes in $REPO_CFG (read in this order):"
    local inc p listed="" any=0
    for inc in $(includes "$REPO_CFG"); do
        any=1; p="$(include_path "$inc")"; listed="$listed $p"
        if [ -f "$p" ]; then say "  $inc: present"
        elif [ "$p" = "$USER_CONF" ]; then say "  $inc: MISSING (no personal user/key yet - see: user-conf)"
        else say "  $inc: MISSING ($p)"; fi
    done
    [ "$any" -eq 1 ] || say "  (none)"
    # Hosts of your own may be listed only in the installed config.
    for inc in $(includes "$SSH_HOME/config"); do listed="$listed $(include_path "$inc")"; done
    for p in "$CONF_D"/*.conf; do
        [ -f "$p" ] || continue
        case " $listed " in *" $p "*) ;; *) say "  NOT INCLUDED: $p (ssh ignores it until an ssh config has an Include for it)";; esac
    done
    if [ -f "$USER_CONF" ]; then
        say "local.conf settings:"
        grep -E '^\s*(Host|User|IdentityFile)\b' "$USER_CONF" | sed 's/^/    /'
    fi
    say ""
    say "public keys in $SSH_HOME:"
    local k any=0
    for k in $(pub_keys); do any=1; say "  $k: $(describe "$SSH_HOME/$k")"; done
    [ "$any" -eq 1 ] || say "  (none)"
    say "exported public keys in $REPO_SSH/pubkeys:"
    any=0
    for k in "$REPO_SSH"/pubkeys/*.pub; do [ -f "$k" ] || continue; any=1; say "  $(basename "$k")"; done
    [ "$any" -eq 1 ] || say "  (none - see: export-keys)"
    say "leftovers from the removed adopt-keys:"
    any=0
    for k in $(pub_keys); do
        links_into_repo "$SSH_HOME/$k" || continue
        any=1
        if [ -e "$SSH_HOME/$k" ]; then say "  $k: links into $ADOPT_DIR (undo with: release-keys)"
        else say "  $k: BROKEN link into $ADOPT_DIR (see: release-keys)"; fi
    done
    [ "$any" -eq 1 ] || say "  (none)"
    say "private keys (names only):"
    for k in $(pub_keys); do
        k="${k%.pub}"
        if [ -f "$SSH_HOME/$k" ]; then say "  $k: present (mode $(file_mode "$SSH_HOME/$k"))"
        else say "  $k: MISSING for $k.pub"; fi
    done
    say ""
    if [ -d "$ENV_DIR/.git" ]; then
        local rel="${REPO_SSH#"$ENV_DIR"/}"
        if git -C "$ENV_DIR" check-ignore -q "ssh/x.pub"; then say "git: ssh/*.pub ignored"
        else say "git: ssh/*.pub NOT ignored (a key dropped there would be committable)"; fi
        # The export location is the opposite case: it has to be tracked, or a
        # key could be exported and never reach a pull request.
        if git -C "$ENV_DIR" check-ignore -q "$rel/pubkeys/x.pub"
        then say "git: $rel/pubkeys/*.pub IGNORED (exported keys could never be published)"
        else say "git: $rel/pubkeys/*.pub tracked (exported keys publish by pull request)"; fi
        if git -C "$ENV_DIR" check-ignore -q "$rel/config.d/local.conf"; then say "git: $rel/config.d/local.conf ignored"
        else say "git: $rel/config.d/local.conf NOT ignored (a key or user dropped there would be committable)"; fi
    fi
    local nclean; nclean="$(cleanup_candidates | grep -c .)"
    say "old backup / known_hosts.* files: $nclean (see: cleanup)"
    if [ -f "$REPO_CFG" ]; then
        if ssh -G -F "$REPO_CFG" localhost >/dev/null 2>&1; then say "repo config parses OK"
        else say "repo config PARSE ERROR:"; ssh -G -F "$REPO_CFG" localhost 2>&1 | head -5 | sed 's/^/  /'; fi
    fi
}

need_engine() {
    [ -n "$ENGINE" ] || { say "No env checkout with lib/install-files.bash found; set ENV_SSH_ENV_DIR or BU."; exit 1; }
    [ -f "$REPO_CFG" ] || { say "No $REPO_CFG to copy from."; exit 1; }
}

cmd_install_config() {
    need_engine
    local INSTALL_FORCE=0
    case "${1:-}" in
        --force) INSTALL_FORCE=1 ;;
        "") ;;
        *) say "unknown option $1"; exit 2 ;;
    esac
    ssh_install "$ENV_DIR" "$SSH_HOME" || exit 1
    ssh_list_leftovers "$ENV_DIR" "$SSH_HOME"
    footer
}

cmd_install_conf_d() {
    need_engine
    [ -d "$SSH_HOME" ] || { run mkdir -p "$SSH_HOME"; run chmod 700 "$SSH_HOME"; }
    ssh_conf_d "$ENV_DIR" "$SSH_HOME" || exit 1
    footer
}

# export-keys: hand the work to scripts/export-ssh-pub.sh, the one thing in the
# repo that writes into skel/ssh/pubkeys/. Keeping the naming, the comment scrub and
# the "never stage, never commit" rule in a single implementation is the whole
# point; this command exists only so the skill has one entry point and one flag
# convention. The exporter applies by default and takes --dry-run, which is the
# opposite of every command here, so translate rather than leave two conventions
# in front of the user.
cmd_export_keys() {
    local exporter="$ENV_DIR/scripts/export-ssh-pub.sh" args=() a
    if [ ! -f "$exporter" ]; then
        say "no exporter at $exporter"
        say "export-keys needs the env repo's scripts/ folder; check ENV_DIR (see: paths)."
        exit 1
    fi
    [ "$APPLY" -eq 1 ] || args+=(--dry-run)
    for a in "$@"; do args+=("$a"); done
    printf '+ %s\n' "bash $exporter ${args[*]}"
    # SSH_PUB_HOME keeps the exporter reading the same ~/.ssh this script was
    # pointed at, so ENV_SSH_SSH_HOME is honoured end to end.
    SSH_PUB_HOME="$SSH_HOME" bash "$exporter" "${args[@]+"${args[@]}"}" \
        || { say "FAILED: $exporter"; exit 1; }
    footer
}

# links_into_repo PATH -> 0 when PATH is a symlink whose target is under
# $REPO_SSH, whether or not that target still exists.
links_into_repo() {
    [ -L "$1" ] || return 1
    case "$(readlink "$1")" in "$ADOPT_DIR"/*) return 0 ;; *) return 1 ;; esac
}

# release-keys: the undo for the removed adopt-keys, kept because anyone who ran
# it has live symlinks in ~/.ssh. A key comes back as a regular file at 644 (mv
# carried the source mode in, which for a key adopted from a locked-down ~/.ssh
# could be 600). A link whose target is already gone cannot be recovered here,
# and this says so rather than leaving a broken link in place.
cmd_release_keys() {
    local names="$*" k src dst any=0
    if [ -z "$names" ]; then
        for k in "$ADOPT_DIR"/*.pub; do [ -f "$k" ] && names="$names $(basename "$k")"; done
        # Also every ~/.ssh link into the repo whose target is gone: those have
        # no file in $ADOPT_DIR to list, and they are the ones that need saying.
        for k in "$SSH_HOME"/*.pub; do
            links_into_repo "$k" && [ ! -e "$k" ] || continue
            k="$(basename "$k")"
            case " $names " in *" $k "*) ;; *) names="$names $k" ;; esac
        done
    fi
    for k in $names; do
        case "$k" in *.pub) ;; *) say "skip $k: not a .pub file"; continue;; esac
        any=1
        src="$SSH_HOME/$k"; dst="$ADOPT_DIR/$k"
        if [ ! -f "$dst" ]; then
            if links_into_repo "$src" && [ ! -e "$src" ]; then
                say "CANNOT release $k: $src links to $(readlink "$src"), which is gone."
                say "  This command cannot recover it - the only copy went with that checkout."
                say "  Regenerate the public half from the private key instead:"
                say "    ssh-keygen -y -f $SSH_HOME/${k%.pub} > $src.new && mv $src.new $src && chmod 644 $src"
            else
                say "skip $k: no $dst"
            fi
            continue
        fi
        if [ -L "$src" ]; then
            if [ "$(readlink "$src")" != "$dst" ]; then
                say "skip $k: $src links to $(readlink "$src"), not $dst - resolve by hand"; continue
            fi
            run rm -f "$src"
        elif [ -e "$src" ]; then
            say "skip $k: $src is a regular file, not a link to the repo - resolve by hand"; continue
        fi
        run mv "$dst" "$src"
        run chmod 644 "$src"
    done
    [ "$any" -eq 1 ] || say "nothing to release: no *.pub in $ADOPT_DIR, and no link into it from $SSH_HOME"
    footer
}

cmd_user_conf() {
    local user="" key="" force=0 hosts="*"
    while [ $# -gt 0 ]; do
        case "$1" in
            --hosts) hosts="${2:-}"; shift ;;
            --user) user="${2:-}"; shift ;;
            --key)  key="${2:-}"; shift ;;
            --force) force=1 ;;
            *) say "unknown option $1"; exit 2 ;;
        esac; shift
    done
    [ -n "$user" ] && [ -n "$key" ] || { say "need --user and --key"; exit 2; }
    key="${key/#\~/$HOME}"
    if [ -f "$USER_CONF" ] && [ "$force" -eq 0 ]; then say "$USER_CONF exists; pass --force to replace it."; exit 1; fi
    [ -f "$key" ] || say "WARN: $key does not exist"
    local body
    body="# -----------------------------------------------------------------------------
# File: ~/.ssh/config.d/local.conf   (this machine only)
# Generated by env-ssh on $(date +%Y-%m-%d). Edit freely.
# Included by: ~/.ssh/config  (Include config.d/local.conf), FIRST, so the
# User and IdentityFile here win over every host file.
# -----------------------------------------------------------------------------

Host $hosts
    User $user
    IdentityFile $key"
    [ "$(uname -s)" = "Darwin" ] && body="$body
    XAuthLocation /opt/X11/bin/xauth"
    say "--- $USER_CONF ---"; say "$body"; say "---"
    [ -d "$CONF_D" ] || run mkdir -p "$CONF_D"
    backup "$USER_CONF"
    if [ "$APPLY" -eq 1 ]; then printf '%s\n' "$body" > "$USER_CONF" && chmod 600 "$USER_CONF" && say "+ wrote $USER_CONF"
    else say "would write: $USER_CONF (mode 600)"; fi
    footer
}

cmd_verify() {
    local hosts="$*" h out idf
    if [ -z "$hosts" ]; then   # the first name of each Host line in the included files
        local inc p
        for inc in $(includes "$REPO_CFG"); do
            p="$(include_path "$inc")"; [ -f "$p" ] || continue
            hosts="$hosts $(awk 'tolower($1)=="host" && $2 !~ /[*!?]/ {print $2}' "$p")"
        done
    fi
    [ -n "$hosts" ] || { say "No concrete hosts found; pass host names."; return; }
    for h in $hosts; do
        out="$(ssh -G "$h" 2>&1)" || { say "$h: ssh -G failed: $out"; continue; }
        say "$h -> $(echo "$out" | awk '$1=="user"{u=$2} $1=="hostname"{n=$2} END{print u"@"n}')"
        echo "$out" | awk '$1=="identityfile"{print $2}' | while read -r idf; do
            idf="${idf/#\~/$HOME}"
            if [ -f "$idf" ]; then say "    key $idf"; else say "    key $idf (missing - ssh skips it)"; fi
        done
    done
}

# ---- Permissions ---------------------------------------------------------------
# ssh refuses keys and configs that others can read/write ("UNPROTECTED PRIVATE
# KEY FILE", "Bad owner or permissions"). Rules, as the most permissive allowed mode:
#   ~/.ssh, archive dirs  700               private keys, authorized_keys  600
#   config (and its link target)  644 but recommend 600
#   repo config.d dir  755, its *.conf  644 (shared; must not be g/o-writable)
#   config.d/local.conf  644 but recommend 600
#   *.pub, known_hosts*            644      anything else in ~/.ssh: not g/o-writable
PERM_ISSUES=0
# perm_check PATH MAX_MODE FIX_MODE LABEL  (PATH followed if it is a link)
perm_check() {
    local p="$1" max="$2" fix="$3" label="$4" real m o
    [ -e "$p" ] || return 0
    real="$p"; [ -L "$p" ] && real="$(cd "$(dirname "$p")" && cd "$(dirname "$(readlink "$p")")" 2>/dev/null && pwd -P)/$(basename "$(readlink "$p")")"
    m="$(file_mode "$real")"; o="$(owner_of "$real")"
    if [ "$o" != "$(id -un)" ] && [ "$o" != "root" ]; then
        say "  BAD   $real owned by $o ($label) - fix by hand: chown $(id -un) \"$real\""; PERM_ISSUES=$((PERM_ISSUES+1))
    fi
    if [ $(( 8#$m & ~8#$max )) -ne 0 ]; then
        say "  FIX   $real is $m, want $fix ($label)"; PERM_ISSUES=$((PERM_ISSUES+1))
        run chmod "$fix" "$real"
    else
        say "  ok    $real $m ($label)"
    fi
}

cmd_perms() {
    local f b
    PERM_ISSUES=0
    say "Permissions in $SSH_HOME (owner must be $(id -un)):"
    [ -d "$SSH_HOME" ] || { say "  $SSH_HOME does not exist"; return 0; }
    perm_check "$SSH_HOME" 700 700 "ssh dir"
    if [ -d "$CONF_D" ]; then
        perm_check "$CONF_D" 755 "go-w" "config.d"
        for f in "$CONF_D"/*.conf; do
            [ -f "$f" ] || continue
            if [ "$f" = "$USER_CONF" ]; then perm_check "$f" 644 600 "local.conf"
            else perm_check "$f" 644 "go-w" "host file"; fi
        done
    fi
    [ -d "$SSH_HOME/.env-ssh-archive" ] && perm_check "$SSH_HOME/.env-ssh-archive" 700 700 "archive"
    perm_check "$SSH_HOME/config" 644 600 "config"
    perm_check "$SSH_HOME/config.env" 644 600 "config.env"
    perm_check "$SSH_HOME/authorized_keys" 600 600 "authorized_keys"
    for f in "$SSH_HOME"/*; do
        [ -e "$f" ] || continue
        b="$(basename "$f")"
        [ -d "$f" ] && [ ! -L "$f" ] && continue
        case "$b" in
            config|config.env|config.d|authorized_keys) ;;               # done above
            *.pub)                perm_check "$f" 644 644 "public key" ;;
            known_hosts*|google_compute_known_hosts) perm_check "$f" 644 644 "known hosts" ;;
            *.bak|*.bak-*|*.bak.*|*.old) perm_check "$f" 600 600 "backup" ;;
            *)  if [ -e "$f.pub" ] || [ -L "$f.pub" ] || case "$b" in id_*|google_compute_engine) true;; *) false;; esac; then
                    perm_check "$f" 600 600 "private key"
                else
                    perm_check "$f" 755 "go-w" "other file"
                fi ;;
        esac
    done
    if [ "$PERM_ISSUES" -eq 0 ]; then say "Permissions OK."; return 0; fi
    say "$PERM_ISSUES permission issue(s)."
    footer
    [ "$APPLY" -eq 1 ] || return 3
}

# Backup and stale known_hosts files in SSH_HOME and SSH_HOME/config.d, newest
# first (including a config.d.bak-* folder an older setup left).
# Matches *.bak, *.bak-*, *.bak.*, *.old, known_hosts.* (never known_hosts itself,
# google_compute_known_hosts, keys, or the archive folder).
cleanup_candidates() {
    local d f
    for d in "$SSH_HOME" "$CONF_D"; do
        [ -d "$d" ] || continue
        ( cd "$d" && ls -1t 2>/dev/null ) | while read -r f; do
            case "$f" in
                *.bak|*.bak-*|*.bak.*|*.old|known_hosts.*) echo "$d/$f" ;;
            esac
        done
    done
}
# Group name used by --keep: the file name up to its backup suffix.
cleanup_base() { local b; b="$(basename "$1")"; b="${b%%.bak*}"; b="${b%.old}"; echo "$(dirname "$1")/${b%%.[0-9]*}"; }

cmd_cleanup() {
    local keep=0 mode=archive f base seen="" n line
    while [ $# -gt 0 ]; do
        case "$1" in
            --keep) keep="${2:-0}"; shift ;;
            --delete) mode=delete ;;
            *) say "unknown option $1"; exit 2 ;;
        esac; shift
    done
    local list removes=""; list="$(cleanup_candidates)"
    [ -n "$list" ] || { say "Nothing to clean up in $SSH_HOME."; return; }
    local archive="$SSH_HOME/.env-ssh-archive/$STAMP"
    say "Candidates (newest first; keep=$keep per file, mode=$mode):"
    while read -r f; do
        [ -n "$f" ] || continue
        base="$(cleanup_base "$f")"
        n="$(printf '%s\n' "$seen" | grep -cxF "$base")"
        seen="$seen
$base"
        line="$(mtime_of "$f")"
        if [ "$n" -lt "$keep" ]; then say "  keep    $f  ($line)"; continue; fi
        say "  remove  $f  ($line)"
        removes="$removes
$f"
    done <<EOF
$list
EOF
    [ -n "$removes" ] || { say "Nothing beyond the kept files."; return; }
    [ "$mode" = "archive" ] && run mkdir -p "$archive"
    while read -r f; do
        [ -n "$f" ] || continue
        if [ "$mode" = "archive" ]; then run mv "$f" "$archive/"
        elif [ -d "$f" ] && [ ! -L "$f" ]; then run rm -rf "$f"
        else run rm -f "$f"; fi
    done <<EOF
$removes
EOF
    [ "$mode" = "archive" ] && say "Archive: $archive (delete it later with: rm -rf \"$SSH_HOME/.env-ssh-archive\")"
    footer
}

cmd_test() {
    [ $# -ge 1 ] || { say "usage: test <host>"; exit 2; }
    say "Testing $1 (no prompts, 8s timeout)..."
    if ssh -o BatchMode=yes -o ConnectTimeout=8 "$1" true 2>&1; then say "OK: logged in to $1"
    else say "FAILED: see the error above"; exit 1; fi
}

case "${1:-}" in
    paths)        cmd_paths ;;
    status)       cmd_status ;;
    install-config|link-config) shift; cmd_install_config "$@" ;;
    install-conf-d|link-conf-d) cmd_install_conf_d ;;
    export-keys)  shift; cmd_export_keys "$@" ;;
    release-keys) shift; cmd_release_keys "$@" ;;
    adopt-keys)   say "adopt-keys is gone."
                  say "It moved ~/.ssh/*.pub into $ADOPT_DIR and linked them back, but that folder is"
                  say "git-ignored, so the keys never travelled with the repo and nothing read them."
                  say "  export-keys   copy public keys to skel/ssh/pubkeys/ (the one export location)"
                  say "  release-keys  undo an adopt-keys you already ran"
                  exit 2 ;;
    user-conf)    shift; cmd_user_conf "$@" ;;
    verify)       shift; cmd_verify "$@" ;;
    test)         shift; cmd_test "$@" ;;
    cleanup)      shift; cmd_cleanup "$@" ;;
    perms)        cmd_perms; exit $? ;;
    *) sed -n '6,/^# ----/{/^# ----/d;s/^# \{0,1\}//;p;}' "${BASH_SOURCE[0]}"; exit 2 ;;
esac
