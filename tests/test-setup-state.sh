#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-setup-state.sh
# Description: setup-env.sh state: the move of ~/.setup-env.log and
#              ~/.setup-env.manifest into the config folder, and ENV_AUTOLOAD=1
#              for an env.sh source line that has no setup marker above it.
#
# Usage: tests/test-setup-state.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"
T="$(mktemp -d "${TMPDIR:-/tmp}/setup-state.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
unset XDG_CONFIG_HOME SETUP_ENV_LOG SETUP_ENV_MANIFEST

pass=0
fail=0
check() { # name, condition (evaluated)
    if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
    else echo "  FAIL $1"; fail=$((fail + 1)); fi
}

# shellcheck source=../lib/common.bash
. "$REPO/lib/common.bash"

fresh() { rm -rf "$HOME"; mkdir -p "$HOME"; }
NEW="$HOME/.config/env/setup-env.log"
OLD="$HOME/.setup-env.log"

echo "1. state files move into the config folder"
fresh
check "a new machine gets the new path" '[ "$(env_state_file setup-env.log)" = "$NEW" ]'
check "  and nothing is created by asking" '[ ! -e "$NEW" ] && [ ! -e "$OLD" ]'
setup_log "first"
check "setup_log creates the folder and writes there" 'grep -q first "$NEW"'
fresh; echo old-line > "$OLD"
setup_log "second"
check "the old log is moved, then appended to" 'grep -q old-line "$NEW" && grep -q second "$NEW" && [ ! -e "$OLD" ]'
fresh; echo same > "$OLD"; mkdir -p "${NEW%/*}"; ln "$OLD" "$NEW"
env_state_file setup-env.log >/dev/null
check "a move killed between link and remove is finished" '[ ! -e "$OLD" ] && [ "$(cat "$NEW")" = same ]'
fresh; mkdir -p "${NEW%/*}"; echo old > "$OLD"; echo new > "$NEW"
got="$(env_state_file setup-env.log)"
check "when both differ, neither is touched" '[ "$(cat "$OLD")" = old ] && [ "$(cat "$NEW")" = new ] && [ "$got" = "$NEW" ]'
fresh; echo old > "$OLD"; : > "$HOME/.config"
check "when the folder cannot be made, the old file is used" '[ "$(env_state_file setup-env.log)" = "$OLD" ] && [ "$(cat "$OLD")" = old ]'
fresh; echo mine > "$HOME/target"; ln -s "$HOME/target" "$OLD"
check "a link you made is left alone" '[ "$(env_state_file setup-env.log)" = "$OLD" ] && [ -L "$OLD" ]'
fresh
check "XDG_CONFIG_HOME is followed" '[ "$(XDG_CONFIG_HOME="$T/xdg" env_state_file setup-env.manifest)" = "$T/xdg/env/setup-env.manifest" ]'

echo "2. ENV_AUTOLOAD=1 for a source line with no setup marker"
confirm() { return 0; }
RC="$HOME/.zshrc"
D="$HOME/work/env"
lines() { tr '\n' '|' < "$RC"; }
autoload_on() { rc_add_autoload "$RC" "$D" >/dev/null 2>&1; }
fresh; printf 'a\nsource %s/env.sh\nb\n' "$D" > "$RC"; autoload_on
check "added directly above the line" '[ "$(lines)" = "a|ENV_AUTOLOAD=1|source $D/env.sh|b|" ]'
autoload_on
check "  and only once" '[ "$(grep -c ENV_AUTOLOAD "$RC")" = 1 ]'
for spelled in '~/work/env/env.sh' '"$HOME/work/env/env.sh"' '${HOME}/work/env/env.sh'; do
    fresh; printf '. %s\n' "$spelled" > "$RC"; autoload_on
    check "finds $spelled" '[ "$(head -1 "$RC")" = ENV_AUTOLOAD=1 ]'
done
fresh; printf '[ -f %s/env.sh ] &&\n    source %s/env.sh\n' "$D" "$D" > "$RC"; autoload_on
check "goes above a continued statement, not inside it" '[ "$(head -1 "$RC")" = ENV_AUTOLOAD=1 ]'
fresh; printf '# source %s/env.sh\necho %s/env.sh\n' "$D" "$D" > "$RC"; autoload_on
check "a comment or a mention is not a source line" '! grep -q ENV_AUTOLOAD "$RC"'
fresh; printf 'case $- in\n  *i*) source %s/env.sh ;;\nesac\n' "$D" > "$RC"; before="$(cat "$RC")"; autoload_on
check "a line that cannot take it leaves the rc file as it was" '[ "$(cat "$RC")" = "$before" ]'
fresh; printf 'ENV_AUTOLOAD=0\nsource %s/env.sh\n' "$D" > "$RC"; autoload_on
check "a value you set is left alone" '! grep -q "ENV_AUTOLOAD=1" "$RC"'
fresh; printf '# >>> env (setup-env.sh) >>>\nsource /elsewhere/env.sh\n' > "$RC"; autoload_on
check "setup's own block still gets it under the marker" '[ "$(sed -n 2p "$RC")" = ENV_AUTOLOAD=1 ]'

echo "3. the shell step wires ~/.bashrc beside the login rc"
# A copy that is its own main checkout: from a worktree, setup wires the main one.
CO="$T/checkout"; mkdir -p "$CO"
tar -C "$REPO" --exclude=.git --exclude=.claude -cf - . | tar -C "$CO" -xf -
shell_step() { SHELL="$1" bash "$CO/setup-env.sh" -y --only shell -d "$CO" </dev/null >/dev/null 2>&1; }
n() { grep -c '^\[ -f .*/env\.sh' "$1" 2>/dev/null; }
fresh; printf '# mine\n' > "$HOME/.bashrc"; shell_step /bin/zsh; shell_step /bin/zsh
check "a zsh login gets the line in both, once" '[ "$(n "$HOME/.zshrc")" = 1 ] && [ "$(n "$HOME/.bashrc")" = 1 ]'
fresh; shell_step /bin/zsh
check "  and no ~/.bashrc is created for it" '[ ! -e "$HOME/.bashrc" ]'

echo "4. a macOS bash login: ~/.bash_profile only sources ~/.bashrc"
B="$HOME/.bash_profile"; R="$HOME/.bashrc"
ENV_LINK_DIR="$D"; SETUP_ENTRY=""
via() { rc_profile_via_bashrc >/dev/null 2>&1; }
fresh; printf '# mine\n\n# >>> env (setup-env.sh) >>>\nENV_AUTOLOAD=0\nsource %s/env.sh\n# <<< env (setup-env.sh) <<<\n' "$D" > "$B"; via
check "the old block leaves the profile" '! grep -q work/env/env.sh "$B" && grep -q "# mine" "$B"'
check "  which now sources ~/.bashrc" 'grep -q "source \"\$HOME/.bashrc\"" "$B"'
check "  env.sh is wired in ~/.bashrc with your value" 'grep -qx "ENV_AUTOLOAD=0" "$R" && grep -q "work/env/env.sh" "$R"'
before="$(cat "$B" "$R")"; via
check "  and a second run changes nothing" '[ "$(cat "$B" "$R")" = "$before" ]'
fresh; printf 'source %s/env.sh\n' "$D" > "$B"; via
check "a source line you wrote is left in the profile" 'grep -q env.sh "$B" && ! grep -q bashrc "$B"'
fresh; printf 'source ~/.bash_profile\n' > "$R"; : > "$B"; via
check "no loop when ~/.bashrc sources the profile" '! grep -q "source \"\$HOME/.bashrc" "$B"'

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
