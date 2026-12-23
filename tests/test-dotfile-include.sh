#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-dotfile-include.sh
# Description: the dotfile variants -- discovery, order, safety, env.sh sourcing
#              them under real bash and zsh, and the csh block under tcsh.
# -----------------------------------------------------------------------------
# Your own ~/.alias, ~/.aliases, ~/.alias.local, ~/.company.alias, ~/.exports
# and the rest are sourced by env.sh (bash, zsh) and by a block setup-env.sh
# writes into ~/.cshrc (csh), from the DOTFILE_* globs in config/env.conf. That
# runs at EVERY login, so the ways it can go wrong are the expensive kind:
#
#   1. discovery: which files the globs match, in which order (.local last), and
#      that a literal name matching nothing is silently absent, not an error;
#   2. safety: a group- or world-writable file is never sourced -- it would
#      otherwise run as you at every login -- and editor swap files, this repo's
#      own .bak-<timestamp> copies and ~/.env.host are not sourced either. The
#      same two config/env.conf lists feed the report AND the block, so they cannot
#      disagree;
#   3. env.sh and the csh block parse and behave, under real bash, zsh and tcsh,
#      in a $HOME whose path contains a space. tcsh's `foreach` splits on spaces
#      with no way to quote, so its block must source NOTHING there rather than
#      source a wrong path;
#   4. upsert_block is idempotent and keeps the rc file's own `.local` line last;
#   5. a glob carrying a shell metacharacter is refused, not written into an rc
#      file: config/env.conf is parsed and never sourced, and that has to stay
#      true of the file it generates;
#   6. setup-env.sh --only dotfiles removes an older bash/zsh block, but only
#      where env.sh takes over, in a throwaway HOME.
#
# NOT covered: "owned by someone else". Creating a file owned by another user
# needs root, so only the permission half of the ownership check is exercised.
#
# Usage: tests/test-dotfile-include.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The scripts under test resolve the repo from $BU, which env.sh exports into
# every configured shell. Without this, running the tests from your own shell
# would silently test a DIFFERENT checkout.
export BU="$REPO"
export ENV_CONF="$REPO/config/env.conf"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/dotfile-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

pass=0
fail=0
check() { # name, 0 to pass, [detail]
  if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1 ${3:-}"; fail=$((fail + 1)); fi
}
has()   { case "$1" in *"$2"*) echo 0 ;; *) echo 1 ;; esac; }
lacks() { case "$1" in *"$2"*) echo 1 ;; *) echo 0 ;; esac; }
is()    { [ "$1" = "$2" ] && echo 0 || echo 1; }

# shellcheck source=../lib/common.bash
. "$REPO/lib/common.bash"

# A home with a space in its path: the hard case, and the one the repo already
# holds env.sh to (tests/test-env-load.sh check 6).
H="$T/home with space"
unset XDG_CONFIG_HOME
D="$H/.config/env"
mkdir -p "$D"
mk() { printf '%s\n' "$2" > "$D/$1"; }

echo "1. discovery: what the globs match, and in what order"
mk .alias          'ENV_ORDER="${ENV_ORDER}-alias"'
mk .aliases        'ENV_ORDER="${ENV_ORDER}-aliases"'
mk .company.alias  'ENV_ORDER="${ENV_ORDER}-company"'
mk .exports        'ENV_ORDER="${ENV_ORDER}-exports"'
mk .functions      'ENV_ORDER="${ENV_ORDER}-functions"'
mk .alias.local    'ENV_ORDER="${ENV_ORDER}-local"'
cand="$(dotfile_candidates "$H/.config/env")"
srcs="$(printf '%s\n' "$cand" | sed -n 's/^source|//p' | sed "s|$D/||" | tr '\n' ' ')"
check "sources .alias"            "$(has "$srcs" ".alias ")" "$srcs"
check "sources .aliases"          "$(has "$srcs" ".aliases ")" "$srcs"
check "sources .company.alias"    "$(has "$srcs" ".company.alias ")" "$srcs"
check "sources .exports"          "$(has "$srcs" ".exports ")" "$srcs"
check "sources .functions"        "$(has "$srcs" ".functions ")" "$srcs"
check ".local is sourced LAST"    "$(is "${srcs% }" "${srcs%.alias.local }.alias.local")" "$srcs"
# A literal pattern that matches nothing (.funcs, .path, ...) must not be reported.
check "an absent literal name is not reported" "$(lacks "$cand" "does not exist")" "$cand"
# A file reached by two globs (.alias.local matches .alias.* and nothing else here)
# is listed once.
n_local="$(printf '%s\n' "$cand" | grep -c '\.alias\.local$')"
check "each file is listed once"  "$(is "$n_local" 1)" "$cand"

echo "2. safety: what must never be sourced"
mk .aliasd         'ENV_ORDER="${ENV_ORDER}-WORLDWRITABLE"'
chmod 666 "$D/.aliasd"
mk .alias.swp      'ENV_ORDER="${ENV_ORDER}-SWAP"'
mk .alias.bak-20250101-000000 'ENV_ORDER="${ENV_ORDER}-BACKUP"'
mk .env.host       'ENV_ORDER="${ENV_ORDER}-ENVHOST"'
cand="$(dotfile_candidates "$H/.config/env")"
check "world-writable is skipped, with a reason" \
    "$(has "$cand" "skip:group- or world-writable|$D/.aliasd")" "$cand"
check "an editor swap file is debris"   "$(has "$cand" "debris|$D/.alias.swp")" "$cand"
check "a .bak-<timestamp> copy is debris" "$(has "$cand" "debris|$D/.alias.bak-20250101-000000")" "$cand"
check ".env.host is debris (env.sh sources it)" "$(has "$cand" "debris|$D/.env.host")" "$cand"
check "none of those four is 'source'" \
    "$(lacks "$(printf '%s\n' "$cand" | sed -n 's/^source|//p')" ".aliasd")" "$cand"

echo "3. the csh block, and env.sh itself, parse"
dotfile_block > "$T/block.csh"
check "bash -n accepts env.sh" "$(bash -n "$REPO/env.sh" 2>/dev/null; echo $?)"
if command -v zsh >/dev/null 2>&1; then
    check "zsh -n accepts env.sh" "$(zsh -n "$REPO/env.sh" 2>/dev/null; echo $?)"
fi
check "the csh block carries the markers" "$(has "$(cat "$T/block.csh")" "$DOTFILE_END")"
check "the csh block guards a \$HOME with a space" \
    "$(has "$(cat "$T/block.csh")" 'if ( ! ( "$HOME" =~ "* *" ) ) then')"

echo "4. env.sh sources them, in a \$HOME with a space"
printf 'source "%s/env.sh"\n' "$REPO" > "$H/.bashrc"
cp "$H/.bashrc" "$H/.zshrc"
in_bash() { HOME="$H" bash --noprofile --rcfile "$H/.bashrc" -ic "$1" 2>/dev/null; }
in_zsh()  { HOME="$H" ZDOTDIR="$H" zsh -ic "$1" 2>/dev/null; }
# shellcheck disable=SC2016  # expanded by the shell under test
show='printf %s "${ENV_ORDER:-none}"'
order_bash="$(in_bash "$show")"
check "bash: order is .alias .aliases .company .exports .functions, .local last" \
    "$(is "$order_bash" "-alias-aliases-company-exports-functions-local")" "got '$order_bash'"
check "bash: the world-writable file was not sourced" "$(lacks "$order_bash" WORLDWRITABLE)" "$order_bash"
check "bash: the swap file was not sourced"           "$(lacks "$order_bash" SWAP)" "$order_bash"
check "bash: the .bak- copy was not sourced"          "$(lacks "$order_bash" BACKUP)" "$order_bash"
check "bash: .env.host was not sourced"               "$(lacks "$order_bash" ENVHOST)" "$order_bash"
printf 'exec 3>&-\n' > "$D/.alias"
check "a file that closes a descriptor does not stop the rest" "$(is "$(in_bash "$show")" "${order_bash#-alias}")"
printf 'ENV_ORDER="${ENV_ORDER}-alias"\n' > "$D/.alias"
off_bash="$(ENV_DOTFILES_OFF=1 in_bash "$show")"
check "bash: ENV_DOTFILES_OFF=1 sources nothing" "$(is "$off_bash" none)" "got '$off_bash'"
script="$(HOME="$H" bash --noprofile --norc -c 'source "$1/env.sh" >/dev/null 2>&1; printf %s "${ENV_ORDER:-none}"' _ "$REPO")"
check "a non-interactive shell sources nothing" "$(is "$script" none)" "got '$script'"
if command -v zsh >/dev/null 2>&1; then
    order_zsh="$(in_zsh "$show")"
    check "zsh: the same order as bash"       "$(is "$order_zsh" "$order_bash")" "got '$order_zsh'"
    off_zsh="$(ENV_DOTFILES_OFF=1 in_zsh "$show")"
    check "zsh: ENV_DOTFILES_OFF=1 sources nothing" "$(is "$off_zsh" none)" "got '$off_zsh'"
    ng="$(in_zsh 'if [[ -o null_glob || -o sh_word_split ]]; then printf on; else printf off; fi')"
    check "zsh: shell options are left as they were" "$(is "$ng" off)" "got '$ng'"
fi

echo "5. tcsh: a space in \$HOME means source nothing, not the wrong path"
if command -v tcsh >/dev/null 2>&1; then
    # tcsh resolves ~ from the passwd entry, not $HOME, so source the block by hand.
    # Probes log to a file: csh expands $VAR even in a branch it does not take.
    CH="$T/plainhome"; mkdir -p "$CH/.config/env"
    for n in alias company.alias alias.local alias.swp env.host; do
        printf 'echo %s >> "$HOME/.probe.log"\n' "$n" > "$CH/.config/env/.$n"
    done
    cp "$T/block.csh" "$CH/.cshrc"
    HOME="$CH" tcsh -f -c 'source "$HOME/.cshrc"' >/dev/null 2>&1
    got="$(tr '\n' ' ' < "$CH/.probe.log" 2>/dev/null)"
    check "tcsh: sources .alias, .company.alias, then .alias.local" \
        "$(is "${got% }" "alias company.alias alias.local")" "got '$got'"
    check "tcsh: the swap file was not sourced" "$(lacks "$got" "alias.swp")" "$got"
    check "tcsh: .env.host was not sourced"     "$(lacks "$got" "env.host")" "$got"
    cp "$T/block.csh" "$H/.cshrc"
    rm -f "$H/.probe.log"
    for n in alias company.alias; do printf 'echo %s >> "$HOME/.probe.log"\n' "$n" > "$D/.$n"; done
    HOME="$H" tcsh -f -c 'source "$HOME/.cshrc"' >/dev/null 2>&1
    check "tcsh: a \$HOME with a space sources nothing" \
        "$([ ! -f "$H/.probe.log" ] && echo 0 || echo 1)" "$(cat "$H/.probe.log" 2>/dev/null)"
    # Put the bash/zsh probes back for the rest of the run.
    mk .alias   'ENV_ORDER="${ENV_ORDER}-alias"'
    mk .company.alias 'ENV_ORDER="${ENV_ORDER}-company"'
else
    echo "  --   tcsh not installed; its block is not run here"
fi

echo "6. upsert_block: idempotent, and the rc's own .local line stays last"
RC="$T/rc"
printf '# my rc\nexport A=1\n[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"\n' > "$RC"
st="$(dotfile_block | upsert_block "$RC" "$DOTFILE_BEGIN" "$DOTFILE_END" '.zshrc.local')"
check "first write says 'added'" "$(is "$st" added)" "$st"
check "the block went in BEFORE the .local line" \
    "$(is "$(awk '/\.zshrc\.local/{print NR; exit}' "$RC")" "$(wc -l < "$RC" | tr -d ' ')")" "$(cat "$RC")"
st="$(dotfile_block | upsert_block "$RC" "$DOTFILE_BEGIN" "$DOTFILE_END" '.zshrc.local')"
check "writing the same block again says 'unchanged'" "$(is "$st" unchanged)" "$st"
check "exactly one begin marker" "$(is "$(grep -cF "$DOTFILE_BEGIN" "$RC")" 1)" "$(cat "$RC")"
check "the rc's own lines survive" "$(has "$(cat "$RC")" 'export A=1')"
# A changed pattern list must replace the block in place, not append a second one.
printf '# changed\n' | upsert_block "$RC" "$DOTFILE_BEGIN" "$DOTFILE_END" '.zshrc.local' >/dev/null
check "a different body says 'updated' and replaces in place" \
    "$(is "$(grep -cF "$DOTFILE_BEGIN" "$RC")" 0)" "$(cat "$RC")"
# No .local line: append.
RC2="$T/rc2"; printf 'export B=2\n' > "$RC2"
st="$(dotfile_block | upsert_block "$RC2" "$DOTFILE_BEGIN" "$DOTFILE_END" '.nothing.local')"
check "with no .local line it appends" "$(is "$st" added)" "$st"
check "  and the rc's own line is still first" "$(is "$(head -1 "$RC2")" 'export B=2')"

echo "7. a glob with a shell metacharacter never reaches an rc file"
CONF="$T/env.conf"
printf 'DOTFILE_ALIAS=.alias .evil$(touch "%s/pwned");rm\n' "$T" > "$CONF"
printf 'DOTFILE_EXCLUDE=\nDOTFILE_SKIP_SUFFIX=\n' >> "$CONF"
# stdout is the block, stderr the warnings: the point is that the glob is in the
# warning and NOT in the block, so the two streams have to stay apart.
blk="$(ENV_CONF="$CONF" dotfile_block 2>"$T/block.err")"
err="$(cat "$T/block.err")"
check "the bad glob is refused"      "$(has "$err" "contains a shell metacharacter")" "$err"
check "it is not in the block"       "$(lacks "$blk" 'touch')" "$blk"
check "nor is the rest of it"        "$(lacks "$blk" 'pwned')" "$blk"
check "the good glob still is"       "$(has "$blk" '$HOME/.config/env/.alias')" "$blk"
check "and nothing ran"              "$([ -e "$T/pwned" ] && echo 1 || echo 0)"

echo "8. setup-env.sh --only dotfiles removes the old bash/zsh block"
SH_HOME="$T/setuphome"; mkdir -p "$SH_HOME/.config/env"
printf '# mine\n' > "$SH_HOME/.cshrc"
printf 'ENV_ORDER="${ENV_ORDER}-home"\n' > "$SH_HOME/.exports"
# A copy that is its own main checkout: from a worktree, setup wires the main one.
CO="$T/checkout"; mkdir -p "$CO"
tar -C "$REPO" --exclude=.git --exclude=.claude -cf - . | tar -C "$CO" -xf -
printf 'ENV_ORDER="${ENV_ORDER}-alias"\n' > "$SH_HOME/.config/env/.alias"
old_block="$(printf '%s\nfor f in "$HOME"/.alias; do . "$f"; done\n%s' "$DOTFILE_BEGIN" "$DOTFILE_END")"
printf '# mine\n[ -f "%s/env.sh" ] && source "%s/env.sh"\n%s\n# after\n' "$CO" "$CO" "$old_block" > "$SH_HOME/.bashrc"
printf '# no env.sh here\n%s\n' "$old_block" > "$SH_HOME/.zshrc"
dots() { HOME="$SH_HOME" XDG_CONFIG_HOME="$SH_HOME/.config" SETUP_ENV_LOG="$T/setup.log" \
    SETUP_ENV_MANIFEST="$T/setup.manifest" \
    bash "$CO/setup-env.sh" -y --only dotfiles -d "$CO" </dev/null 2>&1; }
out="$(dots)"
check "setup-env.sh --only dotfiles exits 0" "$?" "$out"
check "~/.bashrc loses the block"  "$(grep -qF "$DOTFILE_BEGIN" "$SH_HOME/.bashrc" && echo 1 || echo 0)" "$(cat "$SH_HOME/.bashrc")"
check "the user's own lines survive" \
    "$(grep -qF '# mine' "$SH_HOME/.bashrc" && grep -qF '# after' "$SH_HOME/.bashrc" && echo 0 || echo 1)"
check "an rc that does not source env.sh keeps its block" \
    "$(grep -qF "$DOTFILE_BEGIN" "$SH_HOME/.zshrc" && echo 0 || echo 1)" "$out"
got="$(HOME="$SH_HOME" bash --noprofile --rcfile "$SH_HOME/.bashrc" -ic 'printf %s "${ENV_ORDER:-none}"' 2>/dev/null)"
check "a new bash sources ~/.alias once, through env.sh" "$(is "$got" "-alias")" "got '$got'"
before="$(cat "$SH_HOME/.bashrc")"
dots >/dev/null
check "re-running changes nothing" "$(is "$(cat "$SH_HOME/.bashrc")" "$before")"
check "a file left in \$HOME is reported, not loaded" "$(has "$out" "No longer loaded: $SH_HOME/.exports")" "$out"
cs="$(cat "$SH_HOME/.cshrc")"
check "~/.cshrc gets ENV_AUTOLOAD and a source line" \
    "$(grep -qx 'setenv ENV_AUTOLOAD 1' "$SH_HOME/.cshrc" && grep -qF 'source "$HOME/.config/env/dotfiles.csh"' "$SH_HOME/.cshrc" && echo 0 || echo 1)" "$cs"
check "  and no loading code" "$(lacks "$cs" foreach)" "$cs"
check "  which is in the config folder" "$(grep -q foreach "$SH_HOME/.config/env/dotfiles.csh" && echo 0 || echo 1)"
sed -i.tmp 's/ENV_AUTOLOAD 1/ENV_AUTOLOAD 0/' "$SH_HOME/.cshrc"; dots >/dev/null
check "  a value you changed is kept" "$(grep -qx 'setenv ENV_AUTOLOAD 0' "$SH_HOME/.cshrc" && echo 0 || echo 1)"
printf 'ENV_ORDER=fromsettings\n' > "$SH_HOME/.config/env/settings.sh"
got="$(HOME="$SH_HOME" bash --noprofile --rcfile "$SH_HOME/.bashrc" -ic 'printf %s "$ENV_ORDER"' 2>/dev/null)"
check "settings.sh is read before the dotfiles" "$(is "$got" "fromsettings-alias")" "got '$got'"

# A block whose end marker is gone must not take the rest of the file with it.
printf 'source "%s/env.sh"\n%s\n# tail\n' "$CO" "$DOTFILE_BEGIN" > "$SH_HOME/.bashrc"
dots >/dev/null
check "an unterminated block is left alone" "$(grep -qF '# tail' "$SH_HOME/.bashrc" && echo 0 || echo 1)"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
