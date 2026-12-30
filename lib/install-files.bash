# shellcheck shell=bash
# =============================================================================
# File:        lib/install-files.bash
# =============================================================================
#
# DESCRIPTION: Copy the repo's files into $HOME and remember what was copied.
#   setup-env.sh, bin/cursor-sync, bin/env-doctor and the /env-ssh skill all
#   install and compare through this one file. Setup never makes a link into
#   the repo, and turns the links an older setup made into copies.
#
#   Sourced after lib/common.bash, with ENV_DIR naming the env checkout. Not
#   named init-*, so env.sh's module loop does not source it into shells.
#
# STATE:
#   ${XDG_CONFIG_HOME:-~/.config}/env/installed.tsv  (or $ENV_STATE_FILE)
#   One line per installed file: destination, sha256 of what is there, source,
#   date. It is what tells "the repo changed, update it" from "you edited it,
#   ask first". Delete it and every differing file counts as yours, which is
#   the safe direction. Rewritten whole through a temporary file and mv.
#   $SETUP_ENV_LOG gets one line per change.
#
# FAILURE AND RECOVERY:
#   A file is written beside its destination and renamed into place, so a
#   killed run leaves the old file or the new one, never half of one (at most a
#   stray .env-install.* file next to it). A linked folder is copied to
#   <dir>.env-staging, verified, renamed to <dir>.env-ready, and only then
#   swapped in; a killed run is finished or redone by the next one. Re-running
#   setup-env.sh is always the fix.
#
# SETTINGS (variables):
#   ENV_DIR         the checkout files are copied from (required)
#   ENV_LINK_DIR    its main worktree (default: ENV_DIR)
#   DRY=1           say what would change and change nothing
#   INSTALL_FORCE=1 replace a differing file without asking (backup kept)
#
# FUNCTIONS:
#   install_state SRC DST     one word: missing, current, stale (unchanged
#                             since installed, repo is newer), edited (changed
#                             since installed), own (never installed here),
#                             foreign (installed from another repo), link (an
#                             env link), foreign-link, folder
#   install_file SRC DST MODE POLICY [QUESTION]
#                             POLICY: managed (install, keep up to date),
#                             offer (ask first, default yes), optin (ask first,
#                             default no; never replaces a file of yours).
#                             Sets INSTALL_RESULT: installed, updated, current,
#                             kept, skipped or failed
#   install_tree SRCDIR DSTDIR POLICY    install_file for every file
#   install_prune DSTDIR SRCDIR          remove unedited copies of files the
#                                        repo no longer has
#   install_step STEP "POLICY..."        the config/install.yaml entries
#   install_unlink_dir DIR               turn a linked folder into a real one
#   ssh_install REPO SSH_HOME            ~/.ssh/config and ~/.ssh/config.d
#   ssh_conf_d REPO SSH_HOME             only ~/.ssh/config.d
#   ssh_list_leftovers REPO SSH_HOME     name plaintext left in the checkout
#   link_is_env LINK SRC                 is LINK one an env setup made?
# =============================================================================

if ! declare -F die >/dev/null 2>&1; then
    printf 'ERROR: lib/install-files.bash must be sourced after lib/common.bash\n' >&2
    return 1 2>/dev/null || exit 1
fi
if ! declare -F yaml_subset_parse >/dev/null 2>&1; then
    # shellcheck source=yaml-subset.bash
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/yaml-subset.bash"
fi

# confirm() reads these, and not every caller is setup-env.sh.
: "${ASSUME_YES:=0}"
if [ -z "${HAVE_TTY:-}" ]; then
    HAVE_TTY=0
    if [ -r /dev/tty ] && { : </dev/tty; } 2>/dev/null; then HAVE_TTY=1; fi
fi

# ---- State ---------------------------------------------------------------------

install_state_file() {
    printf '%s\n' "${ENV_STATE_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/env/installed.tsv}"
}

file_sha() { # file
    local out
    if command -v shasum >/dev/null 2>&1; then out="$(shasum -a 256 < "$1")" || return 1
    else out="$(sha256sum < "$1")" || return 1; fi
    printf '%s\n' "${out%% *}"
}

# install_record DST -> "sha<TAB>source", or 1 when DST was never installed.
install_record() {
    local f; f="$(install_state_file)"
    [ -f "$f" ] || return 1
    D="$1" awk -F'\t' '$1 == ENVIRON["D"] { print $2 "\t" $3; found = 1 } END { exit !found }' "$f"
}

# _install_rewrite DST [LINE] -> drop DST's record, then add LINE.
_install_rewrite() {
    local f tmp; f="$(install_state_file)"; tmp="$f.tmp-$$"
    mkdir -p "$(dirname "$f")" || return 1
    {
        [ ! -f "$f" ] || D="$1" awk -F'\t' '$1 != ENVIRON["D"]' "$f"
        [ -z "${2:-}" ] || printf '%s\n' "$2"
    } > "$tmp" && mv -f "$tmp" "$f"
}

# ---- Setup's own blocks in rc files --------------------------------------------
# The shell and dotfiles steps add marked blocks to the rc copies. A block is not
# your edit: it is ignored when a copy is compared with the repo, and carried
# over when the copy is replaced.

_install_is_rc() {
    case "${1##*/}" in .zshrc|.bashrc|.bash_profile|.cshrc|.tcshrc) return 0 ;; esac
    return 1
}

# _install_split MODE FILE -> MODE "rest": FILE without setup's blocks and
# trailing blank lines; MODE "blocks": only the blocks. Status 1 when a block has
# no end marker.
_install_split() {
    awk -v mode="$1" '
        !on && /^# >>> env( dotfiles)? \(setup-env\.sh\) >>>$/ {
            on = 1; end = $0; sub(/^# >>>/, "# <<<", end); sub(/>>>$/, "<<<", end)
            # The blank line written ahead of a block goes with it.
            if (held > 0) held--
            if (mode == "blocks") printf "\n%s\n", $0
            next
        }
        on { if (mode == "blocks") print; if ($0 == end) on = 0; next }
        mode != "rest" { next }
        /^$/ { held++; next }
        { while (held > 0) { print ""; held-- } print }
        END { exit on }
    ' "$2"
}

# _install_strip FILE OUT -- copy FILE to OUT as the repo would have written it.
# A file that is not an rc file, or has a block with no end marker, is copied as is.
_install_strip() {
    if _install_is_rc "$1" && _install_split rest "$1" > "$2"; then return 0; fi
    cat "$1" > "$2"
}

# _install_sha FILE -> the hash of FILE as _install_strip leaves it.
_install_sha() {
    local tmp sha
    _install_is_rc "$1" || { file_sha "$1"; return; }
    tmp="$(mktemp "${TMPDIR:-/tmp}/env-rc.XXXXXX")" || return 1
    _install_strip "$1" "$tmp" && sha="$(file_sha "$tmp")"
    rm -f "$tmp"
    [ -n "${sha:-}" ] && printf '%s\n' "$sha"
}

# _install_matches SRC DST -> 0 when DST is SRC, setup's blocks aside.
_install_matches() {
    cmp -s "$1" "$2" && return 0
    _install_is_rc "$2" || return 1
    _install_split rest "$2" 2>/dev/null | cmp -s "$1" -
}

install_remember() { # dst src
    [ "${DRY:-0}" -eq 0 ] || return 0
    local sha; sha="$(_install_sha "$1")" || return 1
    [ "$(install_record "$1")" != "$sha"$'\t'"$2" ] || return 0
    _install_rewrite "$1" "$1"$'\t'"$sha"$'\t'"$2"$'\t'"$(date '+%Y-%m-%d %H:%M:%S')"
}

install_forget() { # dst
    [ "${DRY:-0}" -eq 0 ] || return 0
    _install_rewrite "$1"
}

# ---- Looking -------------------------------------------------------------------

_install_real() { realpath "$1" 2>/dev/null || printf '%s\n' "$1"; }

# _install_old_rel REL -> where the repo kept REL before the skel/ folder, or
# nothing. Links and install records from then still name the old path.
_install_old_rel() {
    case "$1" in
        skel/ssh/perms.sh) printf '.ssh/perms.sh\n' ;;
        skel/*)            printf '%s\n' "${1#skel/}" ;;
    esac
}

# link_is_env LINK SRC -> 0 when LINK is a symlink an env setup made for SRC:
# into this checkout or its worktrees, or to the same file of another env
# checkout, or a dangling one that still spells that file.
link_is_env() {
    local target rel root d r
    [ -L "$1" ] || return 1
    target="$(readlink "$1")"
    [ "$target" != "$2" ] || return 0
    rel="${2#"$ENV_DIR"/}"
    if [ -e "$1" ]; then
        target="$(_install_real "$1")"
        [ "$target" != "$(_install_real "$2")" ] || return 0
    fi
    for d in "$ENV_DIR" "${ENV_LINK_DIR:-$ENV_DIR}"; do
        case "$target" in "$d"/*|"$(_install_real "$d")"/*) return 0 ;; esac
    done
    [ "$rel" != "$2" ] || return 1
    for r in "$rel" "$(_install_old_rel "$rel")"; do
        [ -n "$r" ] || continue
        case "$target" in */"$r") ;; *) continue ;; esac
        [ -e "$1" ] || return 0
        root="${target%/"$r"}"
        [ -f "$root/setup-env.sh" ] && [ -f "$root/env.sh" ] && [ -f "$root/lib/common.bash" ] && return 0
    done
    return 1
}

# _install_same_source RECORDED SRC -> 0 when the record names the same file of
# this repo, from whichever checkout of it.
_install_same_source() {
    [ "$1" != "$2" ] || return 0
    local rel="${2#"$ENV_DIR"/}" r found=1
    [ "$rel" != "$2" ] || return 1
    for r in "$rel" "$(_install_old_rel "$rel")"; do
        [ -n "$r" ] || continue
        case "$1" in */"$r") found=0 ;; esac
    done
    [ "$found" -eq 0 ] || return 1
    [ ! -e "$1" ] || case "$1" in "${ENV_LINK_DIR:-$ENV_DIR}"/*|"$ENV_DIR"/*) true ;; *) false ;; esac
}

install_state() { # src dst
    local rec sha
    if [ -L "$2" ]; then
        if link_is_env "$2" "$1"; then echo link; else echo foreign-link; fi
    elif [ -d "$2" ]; then echo folder
    elif [ ! -e "$2" ]; then echo missing
    elif _install_matches "$1" "$2"; then echo current
    elif ! rec="$(install_record "$2")"; then echo own
    elif ! _install_same_source "${rec#*$'\t'}" "$1"; then echo foreign
    else
        sha="$(_install_sha "$2")"
        if [ "$sha" = "${rec%%$'\t'*}" ]; then echo stale; else echo edited; fi
    fi
}

# ---- Writing -------------------------------------------------------------------

_install_backup() { # file -> a copy of what it shows, links followed
    local dest
    : "${STAMP:=$(date +%Y%m%d-%H%M%S)}"
    dest="$(bak_name "$1")"
    if [ "${DRY:-0}" -eq 1 ]; then info "would back up $1 -> $dest"; return 0; fi
    cp "$1" "$dest" || { err "Could not back up $1; it was left as it was."; return 1; }
    ok "Backed up $1 -> $dest"
    setup_log "BACKUP $1 -> $dest"
}

# _install_carry_blocks OLD NEW -- append OLD's setup blocks to NEW.
_install_carry_blocks() {
    [ -f "$1" ] && [ ! -L "$1" ] && _install_is_rc "$1" || return 0
    if _install_split rest "$1" >/dev/null; then
        _install_split blocks "$1" >> "$2"
    else
        warn "$1 has a setup block with no end marker; it was not carried over (see the backup)."
    fi
}

_install_write() { # src dst mode
    local dir tmp
    if [ "${DRY:-0}" -eq 1 ]; then info "would copy $1 -> $2"; return 0; fi
    dir="$(dirname "$2")"
    [ -d "$dir" ] || mkdir -p "$dir" || return 1
    tmp="$(mktemp "$dir/.env-install.XXXXXX")" || return 1
    if cat "$1" > "$tmp" && _install_carry_blocks "$2" "$tmp" &&
       chmod "$3" "$tmp" && mv -f "$tmp" "$2"; then
        install_remember "$2" "$1" || warn "Could not record $2 in $(install_state_file)."
        setup_log "INSTALL $2 <- $1"
        return 0
    fi
    rm -f "$tmp"
    err "Could not install $2; it was left as it was."
    return 1
}

# shellcheck disable=SC2034  # INSTALL_RESULT is read by the callers
# _install_done MESSAGE: say what was done, not on a dry run (which already said
# what it would do).
_install_done() { [ "${DRY:-0}" -eq 1 ] || ok "$@"; }

install_file() { # src dst mode policy [question]
    local src="$1" dst="$2" mode="$3" policy="$4" question="${5:-}" state old why
    INSTALL_RESULT=kept
    [ -f "$src" ] || { warn "$src not found; skipping $dst."; INSTALL_RESULT=failed; return 1; }
    state="$(install_state "$src" "$dst")"
    case "$state" in
        folder)       warn "$dst is a folder; left alone." ;;
        foreign-link) warn "$dst is a link to $(readlink "$dst"), not into env; left alone." ;;
        current)
            [ "${DRY:-0}" -eq 1 ] || chmod "$mode" "$dst"
            install_remember "$dst" "$src"
            INSTALL_RESULT=current
            ok "$dst is up to date" ;;
        link)
            old="$(readlink "$dst")"
            # What the link shows may not be what is about to be installed.
            if [ -f "$dst" ] && ! cmp -s "$src" "$dst"; then
                _install_backup "$dst" || { INSTALL_RESULT=failed; return 1; }
            fi
            _install_write "$src" "$dst" "$mode" || { INSTALL_RESULT=failed; return 1; }
            INSTALL_RESULT=installed
            _install_done "Replaced the link $dst with a copy (it pointed to $old)"
            [ "${DRY:-0}" -eq 1 ] || setup_log "UNLINK $dst -> $old (now a copy)" ;;
        missing)
            case "$policy" in
                offer) confirm "${question:-Install $dst from the repo?}" Y \
                           || { INSTALL_RESULT=skipped; ok "Skipped $dst."; return 0; } ;;
                optin) confirm "${question:-Install $dst from the repo?}" N \
                           || { INSTALL_RESULT=skipped; return 0; } ;;
            esac
            _install_write "$src" "$dst" "$mode" || { INSTALL_RESULT=failed; return 1; }
            INSTALL_RESULT=installed
            _install_done "Installed $dst" ;;
        stale)
            _install_write "$src" "$dst" "$mode" || { INSTALL_RESULT=failed; return 1; }
            INSTALL_RESULT=updated
            _install_done "Updated $dst" ;;
        edited|own|foreign)
            case "$state" in
                edited)  why="you changed it since it was installed" ;;
                own)     why="it was not installed by this setup" ;;
                foreign) why="it was installed from another repo" ;;
            esac
            if [ "${INSTALL_FORCE:-0}" -ne 1 ]; then
                if [ "$policy" = optin ]; then ok "$dst left alone: $why."; return 0; fi
                confirm "$dst differs from the repo's copy ($why). Replace it (a backup is kept)?" N \
                    || { ok "$dst left alone."; return 0; }
            fi
            _install_backup "$dst" || { INSTALL_RESULT=failed; return 1; }
            _install_write "$src" "$dst" "$mode" || { INSTALL_RESULT=failed; return 1; }
            INSTALL_RESULT=updated
            _install_done "Replaced $dst" ;;
    esac
    return 0
}

# _install_tree_files DIR -> its files, NUL-separated and relative. In a git
# checkout, ignored files stay out: they are this machine's, not the repo's.
_install_tree_files() {
    if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        git -C "$1" ls-files -z --cached --others --exclude-standard -- .
    else
        (cd "$1" && find . -type f -print0)
    fi
}

install_tree() { # srcdir dstdir policy
    local src="$1" dst="$2" policy="$3" rel mode old failed=0
    if [ -L "$dst" ]; then
        old="$(readlink "$dst")"
        if ! link_is_env "$dst" "$src"; then
            warn "$dst is a link to $old, not into env; left alone."
            return 0
        fi
        if [ "${DRY:-0}" -eq 1 ]; then info "would replace the link $dst with a copy"; return 0; fi
        rm -f "$dst" || return 1
        ok "Removed the link $dst (it pointed to $old)"
        setup_log "UNLINK $dst -> $old (now a copy)"
    fi
    while IFS= read -r -d '' rel; do
        rel="${rel#./}"
        [ -f "$src/$rel" ] || continue
        mode=644; [ ! -x "$src/$rel" ] || mode=755
        install_file "$src/$rel" "$dst/$rel" "$mode" "$policy" || failed=1
    done < <(_install_tree_files "$src")
    return "$failed"
}

# install_prune DSTDIR SRCDIR: a file that left the repo leaves $HOME too, unless
# you changed it. Only from the main checkout: a branch in a worktree that lacks
# a file says nothing about whether the repo dropped it.
install_prune() {
    local f dst sha src dir was
    [ "${ENV_LINK_DIR:-$ENV_DIR}" = "$ENV_DIR" ] || return 0
    was="$(_install_old_rel "${2#"$ENV_DIR"/}")"
    f="$(install_state_file)"
    [ -f "$f" ] || return 0
    while IFS=$'\t' read -r dst sha src _; do
        case "$dst" in "$1"/*) ;; *) continue ;; esac
        # A record from before skel/ names the old folder; ask about the new one.
        [ -z "$was" ] || case "$src" in "$ENV_DIR/$was"/*) src="$2/${src#"$ENV_DIR/$was"/}" ;; esac
        case "$src" in "$2"/*) ;; *) continue ;; esac
        [ ! -e "$src" ] || continue
        if [ -f "$dst" ] && [ "$(file_sha "$dst")" = "$sha" ]; then
            if [ "${DRY:-0}" -eq 1 ]; then info "would remove $dst (the repo no longer has it)"; continue; fi
            rm -f "$dst" || continue
            ok "Removed $dst (the repo no longer has it)"
            setup_log "REMOVE $dst (retired)"
            dir="$(dirname "$dst")"
            while [ "$dir" != "$1" ] && rmdir "$dir" 2>/dev/null; do dir="$(dirname "$dir")"; done
        elif [ -e "$dst" ]; then
            warn "$dst is no longer in the repo; kept, because you changed it."
        fi
        install_forget "$dst"
    done <<EOF
$(cat "$f")
EOF
}

# ---- config/install.yaml -------------------------------------------------------

_install_conf() { # flat key
    printf '%s\n' "$1" | K="$2" awk -F'\t' '$1 == ENVIRON["K"] { print $2; exit }'
}

# install_step STEP "POLICY..." : install the entries of that step and those
# policies, in file order.
# _install_has_marker DIR "NAME..." -> 0 when DIR holds any of the names (a name
# ending in / must be a folder).
_install_has_marker() {
    local m
    local -a marks
    read -r -a marks <<<"$2"
    for m in "${marks[@]}"; do [ ! -e "$1/$m" ] || return 0; done
    return 1
}

install_step() {
    local flat name src dst mode policy question each note off_note kept_note sub
    flat="$(yaml_subset_parse "$ENV_DIR/config/install.yaml" 0)" \
        || die "config/install.yaml could not be read (see above)."
    for name in $(printf '%s\n' "$flat" | awk -F'\t' '{ split($1, a, "."); if (!seen[a[1]]++) print a[1] }'); do
        [ "$(_install_conf "$flat" "$name.step")" = "$1" ] || continue
        policy="$(_install_conf "$flat" "$name.policy")"
        case "$policy" in managed|offer|optin) ;; *) die "config/install.yaml: $name: policy must be managed, offer or optin" ;; esac
        case " $2 " in *" $policy "*) ;; *) continue ;; esac
        src="$(_install_conf "$flat" "$name.source")"
        dst="$(_install_conf "$flat" "$name.dest")"
        mode="$(_install_conf "$flat" "$name.mode")"
        each="$(_install_conf "$flat" "$name.each")"
        question="$(_install_conf "$flat" "$name.question")"
        note="$(_install_conf "$flat" "$name.note")"
        off_note="$(_install_conf "$flat" "$name.off_note")"
        kept_note="$(_install_conf "$flat" "$name.kept_note")"
        [ -n "$src" ] && [ -n "$dst" ] && { [ -n "$mode" ] || [ -n "$each" ]; } \
            || die "config/install.yaml: $name needs source, dest and mode (or each)"
        src="$ENV_DIR/$src"
        dst="${dst/#\~/$HOME}"
        if [ -n "$each" ]; then
            # Every folder of source/ holding one of the names in "each".
            for sub in "$src"/*/; do
                sub="${sub%/}"
                _install_has_marker "$sub" "$each" || continue
                install_tree "$sub" "$dst/$(basename "$sub")" "$policy"
            done
            install_prune "$dst" "$src"
            continue
        fi
        install_file "$src" "$dst" "$mode" "$policy" "$question"
        case "$INSTALL_RESULT" in
            installed) [ -z "$note" ] || info "$note" ;;
            skipped)   [ -z "$off_note" ] || info "$off_note" ;;
            kept)      [ -z "$kept_note" ] || info "$kept_note" ;;
        esac
    done
}

# ---- Folders that were links ---------------------------------------------------

# Names and contents of a folder, to prove a copy of it is whole.
_install_digest() {
    (cd "$1" && { find . -type f -exec cksum {} +; find . -type l -print; }) | LC_ALL=C sort
}

# install_unlink_dir DIR: DIR is a link to a folder; make it a real folder with
# the same files. The folder it pointed to is left as it is.
install_unlink_dir() {
    local dir="$1" staging="$1.env-staging" ready="$1.env-ready" old
    if [ "${DRY:-0}" -eq 1 ]; then info "would turn the link $dir into a real folder"; return 0; fi
    # A run killed between verifying the copy and swapping it in.
    if [ -d "$ready" ]; then
        if [ -L "$dir" ] || [ ! -e "$dir" ]; then
            rm -f "$dir" && mv "$ready" "$dir" && { ok "Finished turning $dir into a real folder"; return 0; }
            err "Could not move $ready to $dir; do it by hand."
            return 1
        fi
        warn "$ready is left from an interrupted run, but $dir exists. Compare them and remove one."
        return 1
    fi
    [ -L "$dir" ] || return 0
    old="$(readlink "$dir")"
    rm -rf "$staging"   # only ever a half-made copy of ours: the link is still in place
    if [ -d "$dir" ]; then
        cp -Rp "$dir/." "$staging" \
            || { rm -rf "$staging"; err "Could not copy $old; $dir is unchanged."; return 1; }
        [ "$(_install_digest "$dir/")" = "$(_install_digest "$staging")" ] \
            || { rm -rf "$staging"; err "$old changed while it was copied; $dir is unchanged. Close whatever writes there and re-run."; return 1; }
    else
        mkdir -p "$staging" || return 1
    fi
    mv "$staging" "$ready" && rm -f "$dir" && mv "$ready" "$dir" \
        || { err "Could not swap $dir; re-run setup-env.sh to finish."; return 1; }
    ok "$dir is now a real folder (it pointed to $old)"
    setup_log "UNLINK $dir -> $old (now a folder)"
}

# ---- SSH -----------------------------------------------------------------------

# _ssh_include_env REPO CFG STATE: CFG is not env's to replace, so it has to
# Include env's copy, config.env.
_ssh_include_env() {
    local repo="$1" cfg="$2" d line old="" tmp
    case "$3" in
        foreign-link|foreign|folder)
            grep -qsE '^[[:space:]]*Include[[:space:]]+(~/\.ssh/)?config\.env([[:space:]]|$)' "$cfg" \
                && { ok "$cfg already includes config.env"; return 0; }
            warn "$cfg belongs to something else; left alone. Add 'Include config.env' as its first line to use env's SSH config."
            return 0 ;;
    esac
    if grep -qsE '^[[:space:]]*Include[[:space:]]+(~/\.ssh/)?config\.env([[:space:]]|$)' "$cfg"; then
        ok "$cfg already includes config.env"
        return 0
    fi
    # The line an older setup added, naming the checkout.
    for d in "$repo" "$ENV_DIR" "${ENV_LINK_DIR:-$ENV_DIR}"; do
        line="Include $d/ssh/config"
        grep -qxF "$line" "$cfg" 2>/dev/null && { old="$line"; break; }
    done
    if [ -n "$old" ]; then
        confirm "Change '$old' in $cfg to 'Include config.env'?" Y || { ok "$cfg left alone."; return 0; }
    else
        confirm "$cfg is your own file. Add 'Include config.env' at its top?" Y || { ok "$cfg left alone."; return 0; }
    fi
    if [ "${DRY:-0}" -eq 1 ]; then info "would add 'Include config.env' to $cfg"; return 0; fi
    _install_backup "$cfg" || return 1
    tmp="$(mktemp "$(dirname "$cfg")/.env-install.XXXXXX")" || return 1
    if [ -n "$old" ]; then
        OLD="$old" awk '$0 == ENVIRON["OLD"] { print "Include config.env"; next } { print }' "$cfg" > "$tmp"
    else
        { printf 'Include config.env\n\n'; cat "$cfg"; } > "$tmp"
    fi && chmod 600 "$tmp" && mv -f "$tmp" "$cfg" \
        || { rm -f "$tmp"; err "Could not edit $cfg; it was left as it was."; return 1; }
    ok "$cfg now includes config.env"
    setup_log "SSH added Include config.env to $cfg"
}

# ssh_conf_d REPO SSH_HOME: SSH_HOME/config.d is a real folder. skel/ssh/config
# Includes config.d/<file> relative to SSH_HOME, and your user, key and
# host list live there, outside the repo.
ssh_conf_d() {
    local repo="$1" dir="$2/config.d" src
    src="$(env_ssh_src "$repo")/config.d"
    if [ -L "$dir" ] && ! link_is_env "$dir" "$src"; then
        warn "$dir is a link to $(readlink "$dir"), not into env; left alone."
        return 0
    fi
    if [ -L "$dir" ] || [ -d "$dir.env-ready" ]; then
        install_unlink_dir "$dir" || return 1
    fi
    [ "${DRY:-0}" -eq 1 ] || { mkdir -p "$dir" && chmod 700 "$dir"; }
}

# ssh_install REPO SSH_HOME: REPO's shared config becomes SSH_HOME/config, or
# SSH_HOME/config.env beside a config of your own.
ssh_install() {
    local repo="$1" home="$2" src state
    src="$(env_ssh_src "$repo")/config"
    [ -f "$src" ] || { warn "$src not found; skipping SSH."; return 1; }
    if [ ! -d "$home" ] && [ "${DRY:-0}" -eq 0 ]; then mkdir -p "$home" && chmod 700 "$home"; fi

    # config.d first: the files an Include names must be there when ssh reads them.
    ssh_conf_d "$repo" "$home" || return 1

    state="$(install_state "$src" "$home/config")"
    case "$state" in
        missing|current|stale|edited|link)
            install_file "$src" "$home/config" 600 managed ;;
        *)
            install_file "$src" "$home/config.env" 600 managed || return 1
            _ssh_include_env "$repo" "$home/config" "$state" ;;
    esac
}

# Plaintext host files left in the checkout, at the old path or the new one.
# They are copied to SSH_HOME/config.d and nothing reads the originals;
# deleting them is yours.
ssh_list_leftovers() { # repo ssh_home
    local d f list
    [ -d "$2/config.d" ] && [ ! -L "$2/config.d" ] || return 0
    for d in "$1/ssh/config.d" "$1/skel/ssh/config.d"; do
        list=""
        for f in "$d"/*.conf; do
            [ -f "$f" ] && list="$list $(basename "$f")"
        done
        [ -z "$list" ] || info "No longer read, delete when you like: $d/{${list# }} (the ones in use are in $2/config.d)"
    done
}
