#!/usr/bin/env bash
# =============================================================================
# File:        lib/common.bash
# =============================================================================
#
# DESCRIPTION:
#   Shared functions for this repo. Sourced by env.sh (so a shell has the log
#   helpers), by bin/ scripts, by tools/lib.sh, and by setup-env.sh. Sourcing
#   defines functions only. It is not named init-*, so the env.sh loop does
#   not pick it up a second time.
#
#   bootstrap.sh copies the small helpers (ok, warn, die, err, success, have,
#   ask, confirm, norm_path, and the two functions they call). It cannot source
#   this file: it runs before a clone exists. tests/check-helper-drift.sh keeps
#   those copies identical.
#
# OUTPUT:
#   info, info_bold, warn, err, debug, success, ok, die, bu_print, print
#   warn prints at the default verbosity (BU_VERBOSE_LEVEL >= 0). debug needs 2.
#   ok is success. die prints with err and exits 1.
#
# OTHER:
#   have, norm_path, file_mode, ask, confirm, show_help, handle_help
#   cursor_os, cursor_user_dir, cursor_state_db, cursor_find_cli, cursor_running
#   editor_open
#   pkg_mgr, linux_pkg, can_root, as_root, pkg_install
#   setup_env_main   (the setup-env.sh steps)
#
# =============================================================================

# Colors, if the caller has not loaded them yet. Works from bash and zsh, and
# when $BU is not set (tools/install_*.sh, the first lines of a bin/ script).
if [[ -z "${RESET:-}" ]]; then
    if [[ -n "${BASH_SOURCE:-}" ]]; then
        _COMMON_PATH="${BASH_SOURCE[0]}"
    elif [[ -n "${ZSH_VERSION:-}" ]]; then
        # shellcheck disable=SC2296  # zsh prompt expansion, not bash
        _COMMON_PATH="${(%):-%N}"
    else
        _COMMON_PATH="$0"
    fi
    _COMMON_DIR="$(cd "$(dirname "${_COMMON_PATH}")" && pwd)"
    # shellcheck source=term-colors.bash
    source "$_COMMON_DIR/term-colors.bash"
    unset _COMMON_PATH _COMMON_DIR
fi
if ! type main_checkout_path >/dev/null 2>&1; then
    if [[ -n "${BASH_SOURCE:-}" ]]; then
        _MC_PATH="${BASH_SOURCE[0]}"
    elif [[ -n "${ZSH_VERSION:-}" ]]; then
        # shellcheck disable=SC2296
        _MC_PATH="${(%):-%N}"
    else
        _MC_PATH="$0"
    fi
    # shellcheck source=main-checkout.bash
    source "$(cd "$(dirname "$_MC_PATH")" && pwd)/main-checkout.bash"
    unset _MC_PATH
fi

# -1 = errors only, 0 = info/success/warn/error (default), 2 = + debug
export BU_VERBOSE_LEVEL=${BU_VERBOSE_LEVEL:-0}

# ---- Output (copied into bootstrap.sh) --------------------------------------
_get_caller_info() {
    # The frame to report is the caller of the logging helper, not the helper:
    # die() calls err(), so with die in the stack the caller is one frame
    # further out (before this, die reported its own line in common.bash).
    if [[ -n "${ZSH_VERSION:-}" ]]; then
        # funcfiletrace = call sites ([1] called us, [2] called err/debug);
        # funcsourcetrace would give where functions were defined.
        # shellcheck disable=SC2154  # funcfiletrace and funcstack are zsh variables
        local trace=("${funcfiletrace[@]}") zdepth=2
        while [[ "${funcstack[$((zdepth + 1))]:-}" == "die" ]]; do zdepth=$((zdepth + 1)); done
        if [[ ${#trace[@]} -ge $zdepth ]]; then
            echo "${trace[$zdepth]##*:}:$(basename "${trace[$zdepth]%:*}" 2>/dev/null)"
            return
        fi
    fi

    local depth=1
    while [[ "${FUNCNAME[$((depth + 1))]:-}" == "die" ]]; do depth=$((depth + 1)); done
    local lineno="${BASH_LINENO[$depth]:-}"
    local file="${BASH_SOURCE[$((depth + 1))]:-}"
    echo "${lineno}:$(basename "${file}" 2>/dev/null)"
}

_get_timestamp() {
    [[ "${BU_LOG_SHOWDATES:-0}" = "1" ]] && echo "[$(date '+%Y-%m-%d %H:%M:%S')] "
}

err() {
    local caller_info; caller_info="$(_get_caller_info)"
    if [[ "${BU_VERBOSE_LEVEL:-0}" -gt -1 ]]; then
        echo -e "${ERR_COLOR:-\033[0;31m}Error: $(_get_timestamp)[${caller_info}] $*${RESET:-\033[0m}" >&2
    fi
}

warn() {
    if [[ "${BU_VERBOSE_LEVEL:-0}" -ge 0 ]]; then
        echo -e "${WARN_COLOR:-\033[0;33m}$(_get_timestamp)Warning: $*${RESET:-\033[0m}" >&2
    fi
}

info() {
    if [[ "${BU_VERBOSE_LEVEL:-0}" -ge 0 ]]; then
        echo -e "${INFO_COLOR:-\033[0;36m}$(_get_timestamp)Info: $*${RESET:-\033[0m}"
    fi
}

info_bold() {
    if [[ "${BU_VERBOSE_LEVEL:-0}" -ge 0 ]]; then
        echo -e "${BOLD:-\033[1m}${INFO_COLOR:-\033[0;36m}$(_get_timestamp)Info: $*${RESET:-\033[0m}"
    fi
}

debug() {
    if [[ "${BU_VERBOSE_LEVEL:-0}" -ge 2 ]]; then
        local caller_info; caller_info="$(_get_caller_info)"
        echo -e "${DEBUG_COLOR:-\033[0;35m}$(_get_timestamp)Debug [${caller_info}]: $*${RESET:-\033[0m}"
    fi
}

success() {
    if [[ "${BU_VERBOSE_LEVEL:-0}" -ge 0 ]]; then
        echo -e "${SUCCESS_COLOR:-\033[0;32m}$(_get_timestamp)$*${RESET:-\033[0m}"
    fi
}

ok() { success "$@"; }

die() { err "$@"; exit 1; }

bu_print() {
    if [[ "${BU_VERBOSE_LEVEL:-0}" -ge 0 ]]; then
        if [[ $# -eq 0 ]]; then
            printf "\n"
        else
            printf "$@"
            printf "\n"
        fi
    fi
}

# Avoid shadowing zsh's builtin print used in prompts; enable shim only when requested.
if [[ -z "${ZSH_VERSION:-}" ]] || [[ "${BU_ENABLE_PRINT_SHIM:-0}" == "1" ]]; then
    print() { bu_print "$@"; }
fi

# ---- Small helpers (have, norm_path, ask, confirm copied into bootstrap.sh) --
have() { command -v "$1" >/dev/null 2>&1; }

# Absolute path: ~ expanded, relative made absolute, no trailing slash.
norm_path() {
    local p="$1"
    p="${p/#\~/$HOME}"
    case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
    while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p="${p%/}"; done
    printf '%s' "$p"
}

# ask "Question" default  -> echoes the answer (default when -y or no terminal)
ask() {
    local q="$1" def="${2:-}" ans
    if [ "$ASSUME_YES" -eq 1 ] || [ "$HAVE_TTY" -eq 0 ]; then echo "$def"; return; fi
    read -r -p "  $q [$def]: " ans </dev/tty
    echo "${ans:-$def}"
}

# confirm "Question" [Y|N]  -> exit status 0 for yes
confirm() {
    local q="$1" def="${2:-Y}" ans hint="[Y/n]"
    [ "$def" = "N" ] && hint="[y/N]"
    if [ "$ASSUME_YES" -eq 1 ]; then [ "$def" = "Y" ]; return; fi
    if [ "$HAVE_TTY" -eq 0 ]; then [ "$def" = "Y" ]; return; fi
    read -r -p "  $q $hint " ans </dev/tty
    ans="${ans:-$def}"
    case "$ans" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

# confirm_danger "line"...  -> one last confirmation, in bold red, for work that
# cannot be undone (a reinstall that moves ~/.pyenv aside and rebuilds it).
# Unlike confirm, it wants the whole word "yes": a stray "y" should not cost you
# every Python you have built. It NEVER answers itself - -y and a missing
# terminal both mean no - so a scripted run has to say so with its own flag
# (tools/install.sh --allow-destructive) instead of being assumed into it.
# A new helper on purpose: confirm() is byte-compared against bootstrap.sh by
# tests/check-helper-drift.sh and must not grow a second behaviour.
confirm_danger() {
    local l ans
    for l in "$@"; do echo -e "${BRED:-\033[1;31m}$l${RESET:-\033[0m}" >&2; done
    if [ "${ASSUME_YES:-0}" -eq 1 ] || [ "${HAVE_TTY:-0}" -eq 0 ]; then
        warn "This needs a terminal to confirm, so it is treated as no."
        return 1
    fi
    echo -e "${BRED:-\033[1;31m}  Type yes to go ahead; anything else skips it.${RESET:-\033[0m}" >&2
    read -r -p "  yes/no [no]: " ans </dev/tty
    [ "$ans" = yes ]
}

# Octal permission bits (GNU and macOS stat). GNU stat goes first: its -f means
# "file system" and prints a dump to stdout before failing, while BSD stat rejects
# -c without printing anything.
file_mode() {
    stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"
}

# Print a script's header comment (between its 2nd and 3rd "# ====" lines).
show_help() {
    awk 'NR > 1 && /^# =+$/ { if (++n == 3) exit; next } n == 2 { sub(/^# ?/, ""); if (!body && $0 == "") next; body = 1; print }' "${1:-$0}"
}

handle_help() {
    case "${1:-}" in -h|--help) show_help; exit 0 ;; esac
}

# ---- Cursor -------------------------------------------------------------------
cursor_os() {
    case "$(uname -s)" in Darwin) echo mac ;; *) echo linux ;; esac
}

cursor_user_dir() {
    if [ -n "${CURSOR_USER_DIR:-}" ]; then echo "$CURSOR_USER_DIR"; return; fi
    if [ "$(cursor_os)" = mac ]; then echo "$HOME/Library/Application Support/Cursor/User"
    else echo "${XDG_CONFIG_HOME:-$HOME/.config}/Cursor/User"; fi
}

vscode_user_dir() {
    if [ -n "${VSCODE_USER_DIR:-}" ]; then echo "$VSCODE_USER_DIR"; return; fi
    if [ "$(cursor_os)" = mac ]; then echo "$HOME/Library/Application Support/Code/User"
    else echo "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User"; fi
}

# editor_present cursor|vscode -> 0 when that editor (or a test override) is here
editor_present() {
    local dir
    case "$1" in
        cursor)
            [ -n "${CURSOR_USER_DIR:-}" ] && return 0
            dir="$(cursor_user_dir)"
            [ -d /Applications/Cursor.app ] || [ -d "$HOME/Applications/Cursor.app" ] || have cursor || [ -f "$dir/settings.json" ]
            ;;
        vscode)
            [ -n "${VSCODE_USER_DIR:-}" ] && return 0
            dir="$(vscode_user_dir)"
            [ -d "/Applications/Visual Studio Code.app" ] || [ -d "$HOME/Applications/Visual Studio Code.app" ] || have code || [ -f "$dir/settings.json" ]
            ;;
        *) return 1 ;;
    esac
}

# editor_user_settings cursor|vscode -> that editor's User/settings.json
editor_user_settings() {
    case "$1" in
        cursor) echo "$(cursor_user_dir)/settings.json" ;;
        vscode) echo "$(vscode_user_dir)/settings.json" ;;
    esac
}

editor_user_keybindings() {
    case "$1" in
        cursor) echo "$(cursor_user_dir)/keybindings.json" ;;
        vscode) echo "$(vscode_user_dir)/keybindings.json" ;;
    esac
}

# Set one simple key in a User/settings.json. VALUE is a JSON token: "editor",
# false, true. VS Code and Cursor keep comments, so this edits the text rather
# than parsing JSON. A missing file is created. A link is left alone.
editor_set_setting() {
    local dst="$1" label="$2" key="$3" value="$4" dir tmp rc
    : "${STAMP:=$(date +%Y%m%d-%H%M%S)}"
    dir="$(dirname "$dst")"
    if [ -L "$dst" ]; then
        warn "$label settings.json is a link; left alone. Fix: replace the link with a real file, then re-run."
        return 1
    fi
    mkdir -p "$dir" || { warn "Could not create $dir"; return 1; }
    if [ ! -f "$dst" ] || [ ! -s "$dst" ]; then
        [ -f "$dst" ] && backup "$dst"
        printf '%s\n' '{' "    \"$key\": $value" '}' > "$dst" \
            && { ok "Created $label settings with $key=$value"; setup_log "EDITOR $label $key=$value (created $dst)"; return 0; }
        warn "Could not write $dst"
        return 1
    fi
    if ! have python3; then
        warn "python3 is needed to edit $dst; $label $key was left as it is."
        return 1
    fi
    tmp="$dst.env-install.$$"
    rc=0
    python3 - "$dst" "$tmp" "$key" "$value" <<'PY' || rc=$?
import re, sys
src, dest, key, value = sys.argv[1:5]
text = open(src, encoding="utf-8").read()
token = re.escape(value)
if re.search(r'"%s"\s*:\s*%s(?=\s*[,}\n])' % (re.escape(key), token), text):
    sys.exit(3)
replaced, n = re.subn(
    r'("%s"\s*:\s*)("[^"]*"|true|false|null|-?\d+(?:\.\d+)?)' % re.escape(key),
    r'\1' + value,
    text,
    count=1,
)
if n:
    open(dest, "w", encoding="utf-8").write(replaced)
    sys.exit(0)
m = re.search(r"\{", text)
if not m:
    sys.exit(2)
rest = text[m.end():]
entry = '"%s": %s' % (key, value)
if re.match(r"\s*}", rest):
    new = text[: m.start()] + "{\n    %s\n" % entry + rest.lstrip()
else:
    new = text[: m.start()] + "{\n    %s," % entry + rest
open(dest, "w", encoding="utf-8").write(new)
PY
    case "$rc" in
        3) rm -f "$tmp"; ok "$label $key is already $value"; return 0 ;;
        0)
            backup "$dst" || { rm -f "$tmp"; return 1; }
            mv -f "$tmp" "$dst" && { ok "$label $key=$value"; setup_log "EDITOR $label $key=$value ($dst)"; return 0; }
            rm -f "$tmp"; warn "Could not write $dst"; return 1
            ;;
        *)
            rm -f "$tmp"
            warn "Could not set $label $key ($dst)"
            return 1
            ;;
    esac
}

editor_set_terminal_editor() {
    editor_set_setting "$1" "$2" "terminal.integrated.defaultLocation" '"editor"'
}

# Open *.md in the Markdown preview, keeping any other editor associations.
editor_set_markdown_preview() {
    local dst="$1" label="$2" dir tmp rc
    : "${STAMP:=$(date +%Y%m%d-%H%M%S)}"
    dir="$(dirname "$dst")"
    if [ -L "$dst" ]; then
        warn "$label settings.json is a link; left alone. Fix: replace the link with a real file, then re-run."
        return 1
    fi
    mkdir -p "$dir" || { warn "Could not create $dir"; return 1; }
    if [ ! -f "$dst" ] || [ ! -s "$dst" ]; then
        [ -f "$dst" ] && backup "$dst"
        printf '%s\n' '{' '    "workbench.editorAssociations": {' '        "*.md": "vscode.markdown.preview.editor"' '    }' '}' > "$dst" \
            && { ok "Created $label settings so Markdown opens as preview"; setup_log "EDITOR $label markdown preview (created $dst)"; return 0; }
        warn "Could not write $dst"
        return 1
    fi
    if ! have python3; then
        warn "python3 is needed to edit $dst; $label Markdown preview was left as it is."
        return 1
    fi
    tmp="$dst.env-install.$$"
    rc=0
    python3 - "$dst" "$tmp" <<'PY' || rc=$?
import re, sys
src, dest = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8").read()
want = '"*.md": "vscode.markdown.preview.editor"'
if re.search(r'"\*\.md"\s*:\s*"vscode\.markdown\.preview\.editor"', text):
    sys.exit(3)
replaced, n = re.subn(
    r'("\*\.md"\s*:\s*)"[^"]*"',
    r'\1"vscode.markdown.preview.editor"',
    text,
    count=1,
)
if n:
    open(dest, "w", encoding="utf-8").write(replaced)
    sys.exit(0)
m = re.search(r'"workbench\.editorAssociations"\s*:\s*\{', text)
if m:
    rest = text[m.end():]
    if re.match(r"\s*}", rest):
        new = text[: m.end()] + "\n        %s\n    " % want + rest.lstrip()
    else:
        new = text[: m.end()] + "\n        %s," % want + rest
    open(dest, "w", encoding="utf-8").write(new)
    sys.exit(0)
m = re.search(r"\{", text)
if not m:
    sys.exit(2)
block = '"workbench.editorAssociations": {\n        %s\n    }' % want
rest = text[m.end():]
if re.match(r"\s*}", rest):
    new = text[: m.start()] + "{\n    %s\n" % block + rest.lstrip()
else:
    new = text[: m.start()] + "{\n    %s," % block + rest
open(dest, "w", encoding="utf-8").write(new)
PY
    case "$rc" in
        3) rm -f "$tmp"; ok "$label Markdown already opens as preview"; return 0 ;;
        0)
            backup "$dst" || { rm -f "$tmp"; return 1; }
            mv -f "$tmp" "$dst" && { ok "$label Markdown opens as preview"; setup_log "EDITOR $label markdown preview ($dst)"; return 0; }
            rm -f "$tmp"; warn "Could not write $dst"; return 1
            ;;
        *)
            rm -f "$tmp"
            warn "Could not set $label Markdown preview ($dst)"
            return 1
            ;;
    esac
}

# Bind the platform terminal shortcut to a pinned terminal in the editor.
# Other bindings in the file stay. A missing file is created. A link is left alone.
editor_set_terminal_keybinding() {
    local dst="$1" label="$2" dir tmp rc key symbols
    : "${STAMP:=$(date +%Y%m%d-%H%M%S)}"
    dir="$(dirname "$dst")"
    if [ "$(cursor_os)" = mac ]; then key="cmd+t"; symbols="ctrl+cmd+t"
    else key="ctrl+t"; symbols="ctrl+alt+t"; fi
    if [ -L "$dst" ]; then
        warn "$label keybindings.json is a link; left alone. Fix: replace the link with a real file, then re-run."
        return 1
    fi
    mkdir -p "$dir" || { warn "Could not create $dir"; return 1; }
    if ! have python3; then
        warn "python3 is needed to edit $dst; $label terminal shortcut was left as it is."
        return 1
    fi
    tmp="$dst.env-install.$$"
    rc=0
    python3 - "$dst" "$tmp" "$key" "$symbols" <<'PY' || rc=$?
import json, os, sys
src, dest, key, symbols = sys.argv[1:5]
wanted = [
    {"key": key, "command": "-workbench.action.showAllSymbols"},
    {"key": symbols, "command": "workbench.action.showAllSymbols"},
    {
        "key": key,
        "command": "runCommands",
        "args": {"commands": ["workbench.action.createTerminalEditor", "workbench.action.pinEditor"]},
        "when": "terminalProcessSupported || terminalWebExtensionContributedProfile",
    },
]
if os.path.isfile(src) and os.path.getsize(src) > 0:
    try:
        data = json.loads(open(src, encoding="utf-8").read())
    except ValueError:
        sys.exit(2)
    if not isinstance(data, list):
        sys.exit(2)
else:
    data = []
changed = False
# An old Cmd+T / Ctrl+T binding that only opened a panel terminal is replaced.
for item in data:
    if isinstance(item, dict) and item.get("key") == key and item.get("command") == "workbench.action.terminal.new":
        item["command"] = "runCommands"
        item["args"] = {"commands": ["workbench.action.createTerminalEditor", "workbench.action.pinEditor"]}
        item["when"] = "terminalProcessSupported || terminalWebExtensionContributedProfile"
        changed = True
have = {(i.get("key"), i.get("command")) for i in data if isinstance(i, dict)}
for item in wanted:
    pair = (item["key"], item["command"])
    if pair not in have:
        data.append(item)
        have.add(pair)
        changed = True
if not changed:
    sys.exit(3)
open(dest, "w", encoding="utf-8").write(json.dumps(data, indent=4) + "\n")
PY
    case "$rc" in
        3) rm -f "$tmp"; ok "$label $key already opens a pinned terminal in the editor"; return 0 ;;
        0)
            [ -f "$dst" ] && backup "$dst"
            mv -f "$tmp" "$dst" && { ok "$label $key opens a pinned terminal in the editor"; setup_log "EDITOR $label $key terminal editor ($dst)"; return 0; }
            rm -f "$tmp"; warn "Could not write $dst"; return 1
            ;;
        *)
            rm -f "$tmp"
            warn "Could not set $label terminal shortcut ($dst)"
            return 1
            ;;
    esac
}

editor_apply_both() { # FUNCTION SETTINGS_OR_KEYBINDINGS
    local fn="$1" kind="$2" ed
    for ed in cursor vscode; do
        editor_present "$ed" || continue
        if [ "$kind" = keybindings ]; then
            "$fn" "$(editor_user_keybindings "$ed")" "$ed"
        else
            "$fn" "$(editor_user_settings "$ed")" "$ed"
        fi
    done
}

editor_apply_setting_both() { # KEY VALUE
    local key="$1" value="$2" ed
    for ed in cursor vscode; do
        editor_present "$ed" || continue
        editor_set_setting "$(editor_user_settings "$ed")" "$ed" "$key" "$value"
    done
}

# Ask (default yes) for the Cursor/VS Code layout choices, then apply each yes.
editor_terminal_setup() {
    local cursor_on=0 vscode_on=0 shortcut="Cmd+T"
    editor_present cursor && cursor_on=1
    editor_present vscode && vscode_on=1
    [ "$cursor_on$vscode_on" = 00 ] && return 0
    [ "$(cursor_os)" = mac ] || shortcut="Ctrl+T"
    if confirm "Open new terminals in the editor area (main window) in Cursor and VS Code?" Y; then
        editor_apply_setting_both "terminal.integrated.defaultLocation" '"editor"'
    fi
    if confirm "Bind $shortcut to a pinned terminal in the editor in Cursor and VS Code?" Y; then
        editor_apply_both editor_set_terminal_keybinding keybindings
    fi
    if confirm "Hide the minimap in Cursor and VS Code?" Y; then
        editor_apply_setting_both "editor.minimap.enabled" "false"
    fi
    if confirm "Turn off preview tabs in Cursor and VS Code so a click keeps the file open?" Y; then
        editor_apply_setting_both "workbench.editor.enablePreview" "false"
    fi
    if confirm "Start Cursor and VS Code with no editor open?" Y; then
        editor_apply_setting_both "workbench.startupEditor" '"none"'
    fi
    if confirm "Autosave files after a delay, and open Markdown as preview, in Cursor and VS Code?" Y; then
        editor_apply_setting_both "files.autoSave" '"afterDelay"'
        editor_apply_both editor_set_markdown_preview settings
    fi
    if confirm "Format files on save in Cursor and VS Code?" Y; then
        editor_apply_setting_both "editor.formatOnSave" "true"
    fi
    if confirm "Keep Explorer on the left and open Claude Code in the right sidebar in Cursor and VS Code?" Y; then
        editor_apply_setting_both "workbench.sideBar.location" '"left"'
        editor_apply_setting_both "claudeCode.preferredLocation" '"sidebar"'
    fi
    vscode_ai_plugin_setup
    return 0
}

# Bind VS Code's AI shortcut to the chosen plugin. Other bindings stay.
vscode_set_ai_keybinding() {
    local dst="$1" choice="$2" key tmp rc
    : "${STAMP:=$(date +%Y%m%d-%H%M%S)}"
    if [ "$(cursor_os)" = mac ]; then key="ctrl+cmd+i"; else key="ctrl+alt+i"; fi
    if [ -L "$dst" ]; then
        warn "VS Code keybindings.json is a link; left alone. Fix: replace the link with a real file, then re-run."
        return 1
    fi
    mkdir -p "$(dirname "$dst")" || { warn "Could not create $(dirname "$dst")"; return 1; }
    if ! have python3; then
        warn "python3 is needed to edit $dst; the VS Code AI shortcut was left as it is."
        return 1
    fi
    tmp="$dst.env-install.$$"
    rc=0
    python3 - "$dst" "$tmp" "$key" "$choice" <<'PY' || rc=$?
import json, os, sys
src, dest, key, choice = sys.argv[1:5]
managed = {
    "workbench.action.chat.open",
    "-workbench.action.chat.open",
    "claude-vscode.sidebar.open",
    "chatgpt.openSidebar",
}
if choice == "copilot":
    wanted = [{"key": key, "command": "workbench.action.chat.open"}]
elif choice == "claude":
    wanted = [
        {"key": key, "command": "-workbench.action.chat.open"},
        {"key": key, "command": "claude-vscode.sidebar.open"},
    ]
else:
    wanted = [
        {"key": key, "command": "-workbench.action.chat.open"},
        {"key": key, "command": "chatgpt.openSidebar"},
    ]
if os.path.isfile(src) and os.path.getsize(src) > 0:
    try:
        data = json.loads(open(src, encoding="utf-8").read())
    except ValueError:
        sys.exit(2)
    if not isinstance(data, list):
        sys.exit(2)
else:
    data = []
kept = [item for item in data if not (isinstance(item, dict) and item.get("key") == key and item.get("command") in managed)]
new = kept + wanted
if new == data:
    sys.exit(3)
open(dest, "w", encoding="utf-8").write(json.dumps(new, indent=4) + "\n")
PY
    case "$rc" in
        3) rm -f "$tmp"; ok "VS Code $key already opens $choice"; return 0 ;;
        0)
            [ -f "$dst" ] && backup "$dst"
            mv -f "$tmp" "$dst" && { ok "VS Code $key opens $choice"; setup_log "EDITOR vscode $key $choice ($dst)"; return 0; }
            rm -f "$tmp"; warn "Could not write $dst"; return 1
            ;;
        *)
            rm -f "$tmp"
            warn "Could not set the VS Code AI shortcut ($dst)"
            return 1
            ;;
    esac
}

# Apply one VS Code AI plugin as the right-pane default.
vscode_apply_ai_plugin() {
    local choice="$1" settings keys
    settings="$(vscode_user_dir)/settings.json"
    keys="$(vscode_user_dir)/keybindings.json"
    editor_set_setting "$settings" "VS Code" "workbench.sideBar.location" '"left"'
    case "$choice" in
        copilot)
            editor_set_setting "$settings" "VS Code" "chat.disableAIFeatures" "false"
            editor_set_setting "$settings" "VS Code" "chatgpt.openOnStartup" "false"
            ;;
        claude)
            editor_set_setting "$settings" "VS Code" "chat.disableAIFeatures" "true"
            editor_set_setting "$settings" "VS Code" "claudeCode.preferredLocation" '"sidebar"'
            editor_set_setting "$settings" "VS Code" "chatgpt.openOnStartup" "false"
            ;;
        chatgpt)
            editor_set_setting "$settings" "VS Code" "chat.disableAIFeatures" "true"
            editor_set_setting "$settings" "VS Code" "claudeCode.preferredLocation" '"panel"'
            editor_set_setting "$settings" "VS Code" "chatgpt.openOnStartup" "true"
            ;;
        *) return 1 ;;
    esac
    vscode_set_ai_keybinding "$keys" "$choice"
}

# VS Code only: pick copilot, claude or chatGPT for the right pane.
vscode_ai_plugin_setup() {
    local choice
    editor_present vscode || return 0
    choice="$(ask "Preferred VS Code AI plugin (copilot | claude | chatGPT)" claude)"
    choice="$(printf '%s' "$choice" | tr 'A-Z' 'a-z')"
    case "$choice" in
        copilot|claude|chatgpt) ;;
        *) warn "Unknown VS Code AI plugin '$choice'; using claude."; choice=claude ;;
    esac
    vscode_apply_ai_plugin "$choice"
}

cursor_state_db() {
    echo "${CURSOR_STATE_DB:-$(cursor_user_dir)/globalStorage/state.vscdb}"
}

cursor_find_cli() {
    local self="${1:-}" c
    [ -n "$self" ] && self="$(realpath "$self" 2>/dev/null || echo "$self")"
    for c in "${CURSOR_CLI:-}" "$(command -v cursor 2>/dev/null || true)" \
             /usr/local/bin/cursor /usr/bin/cursor \
             "/Applications/Cursor.app/Contents/Resources/app/bin/cursor" \
             "$HOME/Applications/Cursor.app/Contents/Resources/app/bin/cursor"; do
        [ -n "$c" ] && [ -x "$c" ] || continue
        [ -n "$self" ] && [ "$(realpath "$c" 2>/dev/null || echo "$c")" = "$self" ] && continue
        echo "$c"; return 0
    done
    return 1
}

cursor_running() {
    case "${CURSOR_IDE_RUNNING:-}" in 1) return 0 ;; 0) return 1 ;; esac
    if [ "$(cursor_os)" = mac ]; then pgrep -x Cursor >/dev/null 2>&1
    else pgrep -xi cursor >/dev/null 2>&1; fi
}

# ---- Editor -------------------------------------------------------------------
editor_open() {
    local app="${EDITOR_APP:-Cursor.app}" rc
    case "$app" in
        Cursor|Cursor.app)
            if have cursor-ide; then
                cursor-ide "$@"; rc=$?
                [ "$rc" -ne 2 ] && return "$rc"      # 2 = Cursor/sqlite3 not found: try the OS opener
            fi
            app="Cursor.app" ;;
    esac
    if [[ "${OSTYPE:-}" == darwin* ]]; then
        open -a "$app" "$@"
    elif have xdg-open; then
        xdg-open "$@"
    else
        return 1
    fi
}

# ---- Packages -----------------------------------------------------------------
# can_root: true when we are root, sudo needs no password, or /dev/tty can ask.
can_root() {
    [ "$(id -u)" -eq 0 ] && return 0
    have sudo || return 1
    sudo -n true 2>/dev/null && return 0
    [ -r /dev/tty ] && { : </dev/tty; } 2>/dev/null && return 0
    return 1
}

as_root() {
    if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

pkg_mgr() {
    local m
    for m in apt-get dnf yum pacman; do
        have "$m" && { echo "$m"; return 0; }
    done
    return 1
}

# linux_pkg TOOL: the distro package name (default: the same name)
linux_pkg() {
    case "$(pkg_mgr 2>/dev/null):$1" in
        dnf:sqlite3|yum:sqlite3|pacman:sqlite3) echo sqlite ;;
        dnf:vim|yum:vim)                        echo vim-enhanced ;;
        # Fedora and EPEL keep the upstream capitalisation.
        dnf:shellcheck|yum:shellcheck)          echo ShellCheck ;;
        *)                                      echo "$1" ;;
    esac
}

# pkg_install PKG...: brew on macOS, the distro package manager on Linux.
# ${DRY:-0} skips the install and prints the command. Without root on Linux,
# prints the command to run and returns 1.
pkg_install() {
    local mgr cmd
    if [ "$(uname -s)" = Darwin ]; then
        if [ "${DRY:-0}" -eq 1 ]; then echo "[dry-run] brew install $*"; return 0; fi
        have brew || { echo "Homebrew is missing: install it from https://brew.sh, then re-run." >&2; return 1; }
        brew install "$@"
        return $?
    fi
    mgr="$(pkg_mgr)" || { echo "No supported package manager (apt/dnf/yum/pacman): install $* yourself." >&2; return 1; }
    case "$mgr" in
        apt-get) cmd="apt-get install -y" ;;
        dnf)     cmd="dnf install -y" ;;
        yum)     cmd="yum install -y" ;;
        pacman)  cmd="pacman -S --noconfirm" ;;
    esac
    if [ "${DRY:-0}" -eq 1 ]; then echo "[dry-run] sudo $cmd $*"; return 0; fi
    if ! can_root; then
        echo "Root is needed to install $*, and sudo is not available here." >&2
        echo "  Ask an admin, or run as root:  $cmd $*" >&2
        return 1
    fi
    [ "$mgr" = apt-get ] && as_root apt-get update -qq
    # shellcheck disable=SC2086
    as_root $cmd "$@"
}

# _pkg_do VERB PKG...: the shared body of pkg_upgrade and pkg_reinstall. Same
# shape as pkg_install above (brew on macOS, apt/dnf/yum/pacman on Linux, DRY
# prints the command, no root means print it and fail) - only the verb differs.
_pkg_do() {
    local verb="$1" mgr cmd; shift
    if [ "$(uname -s)" = Darwin ]; then
        if [ "${DRY:-0}" -eq 1 ]; then echo "[dry-run] brew $verb $*"; return 0; fi
        have brew || { echo "Homebrew is missing: install it from https://brew.sh, then re-run." >&2; return 1; }
        brew "$verb" "$@"
        return $?
    fi
    mgr="$(pkg_mgr)" || { echo "No supported package manager (apt/dnf/yum/pacman): $verb $* yourself." >&2; return 1; }
    case "$mgr:$verb" in
        apt-get:upgrade)   cmd="apt-get install -y --only-upgrade" ;;
        apt-get:reinstall) cmd="apt-get install -y --reinstall" ;;
        dnf:upgrade)       cmd="dnf upgrade -y" ;;
        dnf:reinstall)     cmd="dnf reinstall -y" ;;
        yum:upgrade)       cmd="yum upgrade -y" ;;
        yum:reinstall)     cmd="yum reinstall -y" ;;
        # pacman has no separate verb: -S on an installed package does both.
        pacman:*)          cmd="pacman -S --noconfirm" ;;
        *) echo "Cannot $verb with $mgr: do it yourself ($*)." >&2; return 1 ;;
    esac
    if [ "${DRY:-0}" -eq 1 ]; then echo "[dry-run] sudo $cmd $*"; return 0; fi
    if ! can_root; then
        echo "Root is needed to $verb $*, and sudo is not available here." >&2
        echo "  Ask an admin, or run as root:  $cmd $*" >&2
        return 1
    fi
    [ "$mgr" = apt-get ] && as_root apt-get update -qq
    # shellcheck disable=SC2086
    as_root $cmd "$@"
}

# pkg_upgrade PKG...: upgrade already-installed packages (tools/ --update).
pkg_upgrade() { _pkg_do upgrade "$@"; }

# pkg_reinstall PKG...: reinstall packages at their current version (--reinstall).
pkg_reinstall() { _pkg_do reinstall "$@"; }

# ---- setup-env.sh -------------------------------------------------------------
# Numbered step heading. bootstrap.sh has its own step() and is not compared.
step() { STEP_N=$((STEP_N + 1)); printf '\n%s==> %s. %s%s\n' "$C_B" "$STEP_N" "$*" "$C_0"; }

# env_config_dir -> where env keeps everything of its own: settings.sh, your
# dotfile variants, the state files and the generated csh code.
env_config_dir() { printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/env"; }

# env_state_file NAME -> the path of setup's state file NAME (setup-env.log or
# setup-env.manifest) under ${XDG_CONFIG_HOME:-~/.config}/env, on stdout.
# Moves an older ~/.NAME there first. The move is `ln` then `rm`: it never
# overwrites, and a run killed between the two is finished by the next call.
# When both exist and differ, both are kept and the new one is used. When the
# move cannot be made (or ~/.NAME is a link you made), the old path is printed.
env_state_file() {
    local new="${XDG_CONFIG_HOME:-$HOME/.config}/env/$1" old="$HOME/.$1" tmp
    if [ -f "$old" ] && [ ! -L "$old" ]; then
        if [ ! -e "$new" ] && mkdir -p "${new%/*}" 2>/dev/null; then
            # Across file systems `ln` fails: copy beside the target, then link.
            if ! ln "$old" "$new" 2>/dev/null; then
                tmp="$new.tmp-$$"
                cp -p "$old" "$tmp" 2>/dev/null && ln "$tmp" "$new" 2>/dev/null
                rm -f "$tmp"
            fi
        fi
        if cmp -s "$old" "$new"; then rm -f "$old"; fi
    fi
    if [ ! -e "$new" ] && [ -f "$old" ]; then new="$old"; fi
    printf '%s\n' "$new"
}

# setup_log MESSAGE...  -> append "<date> <message>" to $SETUP_ENV_LOG (default
# ${XDG_CONFIG_HOME:-~/.config}/env/setup-env.log). Records every change setup-env.sh, tools/install.sh and
# bin/env-toolcheck.sh make, so you can see which tools were installed when.
setup_log() {
    local f="${SETUP_ENV_LOG:-$(env_state_file setup-env.log)}"
    mkdir -p "$(dirname "$f")" 2>/dev/null
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$f" 2>/dev/null || true
}

# bak_name PATH -> PATH.bak-STAMP, or PATH.bak-STAMP-N (N = 1, 2, ...) when that
# name is taken. Two backups of one file in the same second (an overlay repo
# running setup-env.sh and then backing up the same ~/.zshrc) must not overwrite
# each other: the first one holds the only copy of the original.
bak_name() {
    local b="$1.bak-$STAMP" n=1
    [ -e "$b" ] || [ -L "$b" ] || { printf '%s\n' "$b"; return; }
    while [ -e "$b-$n" ] || [ -L "$b-$n" ]; do n=$((n + 1)); done
    printf '%s\n' "$b-$n"
}

backup() {
    [ -e "$1" ] || [ -L "$1" ] || return 0
    local dest; dest="$(bak_name "$1")"
    cp -P "$1" "$dest" && { ok "Backed up $1 -> $dest"; setup_log "BACKUP $1 -> $dest"; }
}

# move_aside PATH: the backup a reinstall needs. backup() above copies with
# cp -P, which cannot copy a folder, and copying a ~/.pyenv with several built
# Pythons in it would be slow and may not even fit. So MOVE it: instant, no
# extra disk on one filesystem, and the old tree survives untouched as the only
# copy of the original. Nothing ever deletes it - reclaiming the space is the
# user's call - so the path is printed as well as logged.
# A missing PATH is a silent no-op, which is what makes a re-run after a failed
# reinstall safe: the first backup is never overwritten (see bak_name).
# Sets MOVED_ASIDE to where the tree went, so the caller can restore from it
# without guessing the name. Empty when there was nothing to move.
# shellcheck disable=SC2034  # MOVED_ASIDE is read by the callers of this function
move_aside() {
    MOVED_ASIDE=""
    [ -e "$1" ] || [ -L "$1" ] || return 0
    : "${STAMP:=$(date +%Y%m%d-%H%M%S)}"
    local dest; dest="$(bak_name "$1")"
    if [ "${DRY:-0}" -eq 1 ]; then echo "[dry-run] mv $1 $dest"; MOVED_ASIDE="$dest"; return 0; fi
    mv "$1" "$dest" || { err "Could not move $1 aside; nothing was changed."; return 1; }
    MOVED_ASIDE="$dest"
    ok "Moved $1 aside -> $dest"
    ok "  To undo:  rm -rf $1 && mv $dest $1"
    setup_log "BACKUP-MOVED $1 -> $dest"
}

# main_checkout DIR -> the main worktree of DIR's repo, or DIR itself when git
# cannot say (not a checkout, or no git). The `source <repo>/env.sh` line this
# script leaves in your rc file has to outlive the checkout that made it: this
# repo's own flow works in <repo>/.claude/worktrees/<name>
# (docs/worktree-flow.md) and `gu worktree --cleanup` deletes those once their PR
# merges. lib/main-checkout.bash is the one reader of that fact.
main_checkout() {
    local dir="$1" main
    main="$(main_checkout_path "$dir")"
    { [ -n "$main" ] && [ -d "$main" ]; } || { printf '%s' "$dir"; return 0; }
    # git resolves every symlink in the path it prints; DIR may not be spelled
    # that way (/tmp on macOS, a symlinked $HOME). The same place keeps DIR's
    # spelling, so an ordinary checkout is never taken for a linked worktree.
    if [ "$(cd "$main" 2>/dev/null && pwd -P)" = "$(cd "$dir" 2>/dev/null && pwd -P)" ]; then
        printf '%s' "$dir"
    else
        printf '%s' "$main"
    fi
}

# claude_skill_kind DIR -> "skill" when DIR has a SKILL.md; "helper" when it is a
# shared kit that skills call by path under ~/.claude/skills: no SKILL.md, but a
# CONVENTIONS.md or a bin/ folder; nothing for anything else (synced/
# and other app folders). setup-env.sh copies both kinds (config/install.yaml
# names the same markers); env-doctor checks both.
claude_skill_kind() {
    if [ -f "$1/SKILL.md" ]; then echo skill
    elif [ -f "$1/CONVENTIONS.md" ] || [ -d "$1/bin" ]; then echo helper
    fi
}

# env_conf_get KEY [FILE]  -> the value of KEY in env.conf, or nothing.
# Parsed with sed, never sourced: a config file must not be able to run
# commands. Strips a trailing comment, surrounding quotes and trailing spaces.
# The last assignment wins, so an appended line overrides an earlier one.
env_conf_get() {
    local key="$1" f="${2:-}"
    [ -n "$f" ] || return 0
    [ -f "$f" ] || return 0
    sed -n "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*//p" "$f" \
        | sed -e 's/[[:space:]]*#.*$//' \
              -e 's/^"\(.*\)"$/\1/' \
              -e "s/^'\(.*\)'\$/\1/" \
              -e 's/[[:space:]]*$//' \
        | tail -1
}

# =============================================================================
# Dotfile variants in $HOME (DOTFILE_* in config/env.conf)
# =============================================================================
# Your own ~/.alias, ~/.aliases, ~/.alias.local, ~/.company.alias, ~/.exports,
# ~/.functions and so on. The installed rc files source them from a marked
# block that do_dotfiles writes; nothing here runs at login. See env.conf for
# the globs and why each default is what it is.
#
# State: the globs live in config/env.conf (one source of truth) and are BAKED into
# the block in each installed rc file. So the rc files stay portable, and the
# way to roll out a pattern change is `setup-env.sh --only dotfiles`, which
# rewrites the block in place. Nothing else mutates it.

DOTFILE_FAMILIES="DOTFILE_ALIAS DOTFILE_PROFILE DOTFILE_ENV DOTFILE_FUNCTIONS"
DOTFILE_BEGIN="# >>> env dotfiles (setup-env.sh) >>>"
DOTFILE_END="# <<< env dotfiles (setup-env.sh) <<<"

# env_ssh_src REPO -> the folder of REPO that holds its shared SSH config:
# skel/ssh, or ssh/ for a repo that layers its own config over env and for a
# checkout from before skel/.
env_ssh_src() {
    if [ ! -f "$1/skel/ssh/config" ] && [ -f "$1/ssh/config" ]; then printf '%s/ssh\n' "$1"
    else printf '%s/skel/ssh\n' "$1"; fi
}

# dotfile_conf_file -> the env.conf these functions read.
# setup-env.sh sets ENV_CONF; every other caller (bin/env-doctor,
# scripts/export-dotfiles.sh, the tests) would otherwise read nothing and
# silently find no globs at all, so resolve it here rather than making each
# caller know.
#
# ENV_CONF first, then the checkout THIS file lives in -- deliberately not $BU,
# which is a login-shell variable that can point at a different checkout
# entirely. scripts/lib.sh pins its own ROOT for the same reason: a stray $BU
# must not redirect what a script in this checkout reads.
dotfile_conf_file() {
    if [ -n "${ENV_CONF:-}" ] && [ -f "$ENV_CONF" ]; then printf '%s' "$ENV_CONF"; return 0; fi
    local d
    d="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)" || return 0
    [ -f "$d/config/env.conf" ] && printf '%s' "$d/config/env.conf"
    return 0
}

# conf_list KEY -> one space-separated item of KEY per line.
# Never unquoted: a glob must reach the rc block as text, not be expanded here.
conf_list() {
    local v
    v="$(env_conf_get "$1" "$(dotfile_conf_file)")"
    [ -n "$v" ] || return 0
    printf '%s\n' "$v" | tr ' \t' '\n\n' | grep -v '^$'
}

dotfile_globs() {   # every family's globs, in family order, one per line
    local key
    for key in $DOTFILE_FAMILIES; do conf_list "$key"; done
}

# conf_array KEY ARRAYNAME -- fill ARRAYNAME with KEY's items, as TEXT.
# `for x in $(conf_list KEY)` would be wrong twice over: an item like `.alias.*`
# is pathname-expanded against the working directory (and with nullglob on it
# vanishes outright), and a bare `~` is tilde-expanded to $HOME. Reading line by
# line expands nothing, so a glob reaches the one place it should be expanded.
conf_array() {
    local key="$1" name="$2" line
    eval "$name=()"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        eval "$name+=(\"\$line\")"
    done <<EOF
$(conf_list "$key")
EOF
}

# dotfile_skipped_suffix PATH -> 0 when it is expected debris (swap, .bak-*, ...)
conf_array_globs() {  # $1 array name <- every family's globs, in family order
    local name="$1" key line
    eval "$name=()"
    for key in $DOTFILE_FAMILIES; do
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            eval "$name+=(\"\$line\")"
        done <<EOF
$(conf_list "$key")
EOF
    done
}

dotfile_skipped_suffix() {
    local base sfx
    local -a sfxs
    base="$(basename "$1")"
    if [ -n "${2:-}" ]; then eval "sfxs=(\${$2[@]+\"\${$2[@]}\"})"
    else conf_array DOTFILE_SKIP_SUFFIX sfxs; fi
    for sfx in ${sfxs[@]+"${sfxs[@]}"}; do
        case "$base" in *"$sfx") return 0 ;; esac
    done
    # backup() writes <file>.bak-<timestamp>, which no fixed suffix matches.
    case "$base" in *.bak-*) return 0 ;; esac
    return 1
}

dotfile_excluded() {  # PATH -> 0 when its exact name is in DOTFILE_EXCLUDE
    local base name
    local -a names
    base="$(basename "$1")"
    if [ -n "${2:-}" ]; then eval "names=(\${$2[@]+\"\${$2[@]}\"})"
    else conf_array DOTFILE_EXCLUDE names; fi
    for name in ${names[@]+"${names[@]}"}; do
        [ "$base" = "$name" ] && return 0
    done
    return 1
}

# dotfile_unsafe_reason PATH -> prints why it must not be sourced; silent when safe.
# -f and -O both follow symlinks, so a link is judged by its target.
dotfile_unsafe_reason() {
    local f="$1"
    [ -e "$f" ] || { printf 'does not exist'; return 0; }
    [ -f "$f" ] || { printf 'not a regular file'; return 0; }
    [ -O "$f" ] || { printf 'owned by someone else'; return 0; }
    [ -r "$f" ] || { printf 'not readable'; return 0; }
    # POSIX find: -perm -MODE means "all of these bits", so ask for each bit
    # separately to mean "either". One fork, and the same flags on macOS and Linux.
    if [ -n "$(find "$f" -maxdepth 0 \( -perm -0020 -o -perm -0002 \) 2>/dev/null)" ]; then
        printf 'group- or world-writable'
        return 0
    fi
    return 0
}

# dotfile_candidates -> "<state>|<path>" per line, in the order a shell sources them:
# family order, alphabetical within a glob, every .local match last.
#   state: source | skip:<reason> | debris
# Read-only. Takes the home to scan as $1 (default $HOME), so it is testable.
dotfile_candidates() {
    local home="${1:-$(env_config_dir)}" pass glob f reason seen=""
    local nullglob_was
    local -a globs
    # env.sh calls this from zsh too, inside $( ), so nothing leaks to the shell.
    [ -z "${ZSH_VERSION:-}" ] || emulate -L sh
    conf_array_globs globs
    local -a _df_excl _df_sfx
    conf_array DOTFILE_EXCLUDE _df_excl
    conf_array DOTFILE_SKIP_SUFFIX _df_sfx
    nullglob_was=""
    if [ -z "${ZSH_VERSION:-}" ]; then
        nullglob_was="$(shopt -p nullglob)"
        shopt -s nullglob
    else
        setopt nullglob
    fi
    for pass in 1 2; do
        for glob in ${globs[@]+"${globs[@]}"}; do
            # The ONE deliberate expansion: the pattern text meets the home directory.
            for f in "$home"/$glob; do
                case "$f" in *.local) [ "$pass" = 2 ] || continue ;; *) [ "$pass" = 1 ] || continue ;; esac
                # A literal name that matches nothing comes through unexpanded. It is
                # simply absent, not a problem, so it is not reported.
                [ -e "$f" ] || continue
                # A file matched by two globs is sourced once, at its first match.
                case "|$seen|" in *"|$f|"*) continue ;; esac
                seen="$seen|$f"
                if dotfile_excluded "$f" _df_excl || dotfile_skipped_suffix "$f" _df_sfx; then
                    printf 'debris|%s\n' "$f"
                    continue
                fi
                reason="$(dotfile_unsafe_reason "$f")"
                if [ -n "$reason" ]; then printf 'skip:%s|%s\n' "$reason" "$f"
                else printf 'source|%s\n' "$f"; fi
            done
        done
    done
    eval "$nullglob_was"
}

# dotfile_block -> the csh/tcsh rc block, on stdout. bash and zsh need no block:
# env.sh sources the same files itself, from dotfile_candidates.
dotfile_block() {
    local globs line
    # Wrapped to ~76 columns with continuations: this lands in someone's rc file,
    # where one 600-column line would be unreadable.
    globs=""
    # Where the block looks. "$HOME" stays symbolic; dotfile_block_csh unquotes it.
    local base
    base="$(env_config_dir)"
    case "$base" in
        "$HOME"/*) base="\"\$HOME\"/${base#"$HOME"/}" ;;
    esac
    local col=0 item
    local -a all
    conf_array_globs all
    for line in ${all[@]+"${all[@]}"}; do
        dotfile_block_quote_ok "$line" || continue
        item="$base/$line"
        if [ -z "$globs" ]; then
            globs="$item"; col=${#item}
        elif [ $((col + ${#item} + 1)) -gt 76 ]; then
            globs="$globs \\
            $item"; col=$((12 + ${#item}))
        else
            globs="$globs $item"; col=$((col + ${#item} + 1))
        fi
    done
    if [ -z "$globs" ]; then
        # Every family is empty: emit a block that does nothing, so re-running
        # setup removes a previously written loop instead of leaving it behind.
        printf '%s\n' "$DOTFILE_BEGIN"
        printf '# No dotfile families are configured (DOTFILE_* in env.conf are all empty).\n'
        printf '%s\n' "$DOTFILE_END"
        return 0
    fi
    dotfile_block_csh "$globs"
}

# A glob goes into shell source, so refuse anything that could end the quoting
# or run a command. env.conf is parsed and never sourced; this keeps that true
# for the file it generates.
dotfile_block_quote_ok() {
    case "$1" in
        *'"'*|*"'"*|*'`'*|*'$'*|*';'*|*'&'*|*'|'*|*'('*|*')'*|*'<'*|*'>'*|*'\'*|*'#'*)
            warn "dotfiles: ignoring glob '$1' from config/env.conf (it contains a shell metacharacter)"
            return 1 ;;
    esac
    return 0
}

# dotfile_block_skip_pattern -> one `|`-joined shell pattern for every name the
# block must not source: the exact names in DOTFILE_EXCLUDE and the suffixes in
# DOTFILE_SKIP_SUFFIX. Without this the block would source ~/.alias.swp,
# ~/.alias.bak-<timestamp> (backup() writes those) and ~/.env.host, which env.sh
# already sources. dotfile_candidates applies the same two lists, so the report
# and the block can never disagree.
dotfile_block_skip_pattern() {
    local out="" item
    local -a names sfxs
    conf_array DOTFILE_EXCLUDE names
    conf_array DOTFILE_SKIP_SUFFIX sfxs
    for item in ${names[@]+"${names[@]}"}; do
        dotfile_block_quote_ok "$item" || continue
        case "$item" in *'*'*|*'?'*|*'['*) continue ;; esac   # exact names only
        out="$out|$item"
    done
    for item in ${sfxs[@]+"${sfxs[@]}"}; do
        dotfile_block_quote_ok "$item" || continue
        out="$out|*$item"
    done
    # backup() writes <file>.bak-<timestamp>, which no fixed suffix matches.
    out="$out|*.bak-*"
    printf '%s' "${out#|}"
}

dotfile_block_doc() {   # the comment every dialect carries, with $1 as the comment leader
    local c="$1"
    printf '%s Sources your own dotfile variants in ~/.config/env: .alias, .aliases, .alias.local,\n' "$c"
    printf '%s .company.alias, .exports, .functions, .path and the rest. GENERATED: the globs\n' "$c"
    printf '%s come from DOTFILE_* in env.conf. Edit them there, then run\n' "$c"
    printf '%s   setup-env.sh --only dotfiles\n' "$c"
    printf '%s to rewrite this block. Anything you write between the markers is lost.\n' "$c"
    printf '%s Order: the env.conf order, alphabetical within a glob, every .local last.\n' "$c"
    printf '%s Skipped on purpose: not a regular file you own, or group- or world-writable,\n' "$c"
    printf '%s which would otherwise run as you at every login. ENV_DOTFILES_OFF=1 skips the\n' "$c"
    printf '%s lot for one shell; env-doctor lists what is sourced and what was skipped.\n' "$c"
}

dotfile_block_csh() {
    local globs="$1" plain
    # tcsh cannot quote a word inside `foreach`: the list is split on whitespace,
    # and a glob has to stay unquoted to expand at all, so there is no spelling
    # that survives a space. Hence "$HOME" here, unquoted, plus the guard below.
    plain="$(printf '%s' "$globs" | sed 's/"\$HOME"/$HOME/g')"
    printf '%s\n' "$DOTFILE_BEGIN"
    dotfile_block_doc '#'
    printf '# tcsh notes. It has no way to ask whether a file is group- or world-writable,\n'
    printf '# so this block checks only "a regular file you own"; bash and zsh check both.\n'
    printf '# And its `foreach` splits the list on spaces with no way to quote, so a $HOME\n'
    printf '# (or a dotfile name) containing a space cannot be walked correctly. It sources\n'
    printf '# nothing in that case rather than source the wrong path.\n'
    printf 'if ( ! $?ENV_DOTFILES_OFF ) then\n'
    printf 'if ( ! ( "$HOME" =~ "* *" ) ) then\n'
    printf '    set _env_df_nm = $?nonomatch\n'
    printf '    set nonomatch\n'
    printf '    foreach _env_df_pass ( 1 2 )\n'
    printf '        foreach _env_df ( \\\n            %s )\n' "$plain"
    printf '            if ( ! -f "$_env_df" ) continue\n'
    printf '            if ( "$_env_df" =~ *.local && $_env_df_pass != 2 ) continue\n'
    printf '            if ( ! ( "$_env_df" =~ *.local ) && $_env_df_pass != 1 ) continue\n'
    printf '            set _env_df_skip = 0\n'
    printf '            foreach _env_df_pat ( %s )\n' "$(dotfile_block_skip_pattern | tr '|' ' ')"
    printf '                if ( "$_env_df:t" =~ $_env_df_pat ) set _env_df_skip = 1\n'
    printf '            end\n'
    printf '            if ( $_env_df_skip ) continue\n'
    printf '            if ( -o "$_env_df" && -r "$_env_df" ) source "$_env_df"\n'
    printf '        end\n'
    printf '    end\n'
    printf '    if ( ! $_env_df_nm ) unset nonomatch\n'
    printf '    if ( $?_env_df ) unset _env_df\n'
    printf '    if ( $?_env_df_pass ) unset _env_df_pass\n'
    printf '    if ( $?_env_df_pat ) unset _env_df_pat\n'
    printf '    if ( $?_env_df_skip ) unset _env_df_skip\n'
    printf '    unset _env_df_nm\n'
    printf 'endif\n'
    printf 'endif\n'
    printf '%s\n' "$DOTFILE_END"
}

# upsert_block FILE BEGIN END [BEFORE]  -- body on stdin.
# Replaces BEGIN..END in FILE when the markers are there; otherwise inserts the
# body before the first line containing BEFORE (so an rc file's own
# `.local` line stays last); otherwise appends. Idempotent, and it never leaves
# FILE half-written: everything goes to a temp file that is moved into place.
# Prints `added`, `updated` or `unchanged`.
upsert_block() {
    local file="$1" begin="$2" end="$3" before="${4:-}" body tmp rc
    body="$(mktemp "${TMPDIR:-/tmp}/env-block.XXXXXX")" || return 1
    cat > "$body"
    [ -f "$file" ] || : > "$file"
    tmp="$(mktemp "${TMPDIR:-/tmp}/env-block.XXXXXX")" || { rm -f "$body"; return 1; }
    rc=$(awk -v begin="$begin" -v end="$end" -v before="$before" -v bodyf="$body" '
        function emit() { while ((getline l < bodyf) > 0) print l; close(bodyf) }
        BEGIN { state = "append" }
        index($0, begin) == 1 && !done { inblock = 1; emit(); done = 1; state = "updated"; next }
        inblock { if (index($0, end) == 1) inblock = 0; next }
        !done && before != "" && index($0, before) { emit(); print ""; done = 1; state = "added"; print; next }
        { print }
        END {
            if (!done) { if (NR > 0) print ""; emit(); state = "added" }
            print state > "/dev/stderr"
        }' "$file" > "$tmp" 2>"$tmp.state"; cat "$tmp.state")
    if cmp -s "$file" "$tmp"; then rc=unchanged; else cat "$tmp" > "$file"; fi
    rm -f "$body" "$tmp" "$tmp.state"
    printf '%s' "$rc"
}

step_enabled() {
    if [ -n "$ONLY" ]; then case " $ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; fi
    case " $SKIP " in *" $1 "*) return 1 ;; *) return 0 ;; esac
}

# Steps after "repo" need a checkout to exist.
need_checkout() { [ -f "$ENV_DIR/env.sh" ] || { warn "$ENV_DIR/env.sh not found (run the repo step first); skipping."; return 1; }; }

# The copy engine, read from the checkout being set up.
need_installer() {
    # shellcheck source=install-files.bash
    . "$ENV_DIR/lib/install-files.bash" \
        || { warn "$ENV_DIR/lib/install-files.bash could not be read; skipping."; return 1; }
}

do_prereqs() {
    step "Checking prerequisites"
    local tool MISSING=() pk=()
    for tool in git curl gh sqlite3; do
        if have "$tool"; then ok "$tool found"; else warn "$tool missing"; MISSING+=("$tool"); fi
    done
    [ ${#MISSING[@]} -gt 0 ] || return 0
    if confirm "Install ${MISSING[*]} now?" Y; then
        for tool in "${MISSING[@]}"; do
            if [ "$tool" = gh ] && [ "$OS" = Linux ]; then
                # gh has no package on many distros (e.g. RHEL): use the release tarball, no root needed.
                if [ -x "$ENV_DIR/tools/install_gh.sh" ]; then
                    if "$ENV_DIR/tools/install_gh.sh"; then setup_log "PREREQ installed: gh (release tarball)"; else warn "gh install failed."; fi
                    continue
                fi
            fi
            pk+=("$(linux_pkg "$tool")")
        done
        if [ ${#pk[@]} -gt 0 ]; then
            if pkg_install "${pk[@]}"; then setup_log "PREREQ installed: ${pk[*]}"
            else warn "Install failed; continuing with what is available."; fi
        fi
    else
        warn "Skipped. Install hints: macOS 'brew install ${MISSING[*]}', Linux use apt/dnf, or tools/install_<name>.sh after the clone."
    fi
    have git || die "git is required."
}

# env_wire_upstream DIR [OWNER/NAME]: in a clone of a fork, make the original the
# `upstream` remote and disable pushing to it (changes go back through PRs). With
# no OWNER/NAME it asks GitHub for the fork's parent; not a fork = nothing to do.
env_wire_upstream() {
    local dir="$1" up="${2:-}" url o
    have git || return 0
    if ! git -C "$dir" remote get-url upstream >/dev/null 2>&1; then
        o="$(git -C "$dir" remote get-url origin 2>/dev/null | sed -E 's#^(https://[^/]+/|git@[^:]+:|ssh://git@[^/]+/)##; s#\.git$##')"
        if [ -z "$up" ] && [ -n "$o" ] && have gh && gh auth status >/dev/null 2>&1; then
            up="$(gh repo view "$o" --json parent --jq 'if .parent then "\(.parent.owner.login)/\(.parent.name)" else "" end' 2>/dev/null)"
        fi
        [ -n "$up" ] || return 0
        confirm "$o is a fork of $up. Add $up as the 'upstream' remote (pushing to it disabled)?" Y || return 0
        url="https://github.com/$up.git"
        case "$(git -C "$dir" remote get-url origin)" in git@*|ssh://*) url="git@github.com:$up.git" ;; esac
        git -C "$dir" remote add upstream "$url" || { warn "Could not add the upstream remote."; return 0; }
    fi
    git -C "$dir" remote set-url --push upstream no_push--send-changes-with-a-PR || return 0
    ok "upstream = $(git -C "$dir" remote get-url upstream); pushing to it is disabled (use /gu-gh-fork-sync)"
}

# env_wire_upstream_logged DIR [OWNER/NAME]: env_wire_upstream, logging it when it adds the remote.
env_wire_upstream_logged() {
    local had=0
    git -C "$1" remote get-url upstream >/dev/null 2>&1 && had=1
    env_wire_upstream "$@"
    if [ "$had" -eq 0 ] && git -C "$1" remote get-url upstream >/dev/null 2>&1; then
        setup_log "REPO added remote upstream -> $(git -C "$1" remote get-url upstream)"
    fi
}

do_repo() {
    step "Repository"
    if [ -d "$ENV_DIR/.git" ]; then
        ok "Found clone at $ENV_DIR"
        if [ "${ENV_JUST_CLONED:-0}" = 1 ]; then
            ok "Already fetched by bootstrap.sh; not pulling again"
        elif confirm "Pull latest changes (fast-forward only)?" Y; then
            if git -C "$ENV_DIR" pull --ff-only; then setup_log "REPO pulled (fast-forward) $ENV_DIR"
            else warn "Pull failed (see the error above); leaving the clone as is."; fi
        fi
        env_wire_upstream_logged "$ENV_DIR" "${ENV_UPSTREAM:-}"
    elif [ -f "$ENV_DIR/env.sh" ]; then
        ok "Found $ENV_DIR (not a git clone, e.g. from a tarball); updates need a real clone"
    else
        [ -e "$ENV_DIR" ] && [ -n "$(ls -A "$ENV_DIR" 2>/dev/null)" ] && die "$ENV_DIR exists and is not a git clone. Move it or use --dir."
        mkdir -p "$(dirname "$ENV_DIR")"
        local cloned=0
        if have gh; then
            if ! gh auth status >/dev/null 2>&1; then
                warn "Not logged in to GitHub."
                if [ "$HAVE_TTY" -eq 1 ] && confirm "Run 'gh auth login' now?" Y; then
                    gh auth login </dev/tty || warn "gh auth login failed."
                fi
            fi
            if gh auth status >/dev/null 2>&1; then
                gh auth setup-git >/dev/null 2>&1 || true   # let plain git pull/push use gh's token
                gh repo clone "$ENV_REPO" "$ENV_DIR" -- --branch "$ENV_BRANCH" && cloned=1
            fi
        fi
        if [ "$cloned" -eq 0 ]; then
            warn "Trying an anonymous HTTPS clone (works only if the repo is public)."
            GIT_TERMINAL_PROMPT=0 git clone --branch "$ENV_BRANCH" "https://github.com/$ENV_REPO.git" "$ENV_DIR" && cloned=1
        fi
        [ "$cloned" -eq 1 ] || die "Could not clone $ENV_REPO. Install gh, run 'gh auth login', and re-run (or use bootstrap.sh with a token)."
        ok "Cloned to $ENV_DIR"
        setup_log "REPO cloned $ENV_REPO (branch $ENV_BRANCH) to $ENV_DIR"
        env_wire_upstream_logged "$ENV_DIR" "${ENV_UPSTREAM:-}"
    fi
    [ -f "$ENV_DIR/env.sh" ] || die "$ENV_DIR/env.sh not found; is this the right repo?"
}

do_hooks() {
    step "Git pre-commit scan"
    need_checkout || return 0

    # This repo is public, so the cost of one careless commit is permanent. The
    # hook is the local half of the gate; .github/workflows/ci.yml is the other
    # half, and catches anything committed with --no-verify.
    local hooks_dir hook
    hooks_dir="$(cd "$ENV_DIR" 2>/dev/null && git rev-parse --git-path hooks 2>/dev/null)" || hooks_dir=""
    if [ -z "$hooks_dir" ]; then
        warn "$ENV_DIR is not a git repository; skipping the pre-commit hook."
        return 0
    fi
    case "$hooks_dir" in /*) ;; *) hooks_dir="$ENV_DIR/$hooks_dir" ;; esac
    hook="$hooks_dir/pre-commit"

    local want
    want="$(hook_body)"
    if [ -f "$hook" ] && [ "$(cat "$hook" 2>/dev/null)" = "$want" ]; then
        ok "pre-commit hook already installed"
        return 0
    fi
    if [ -f "$hook" ] && grep -q "Installed by setup-env.sh (hooks step)" "$hook"; then
        # Ours, from an earlier version. The first one passed every commit once
        # bin/env-scan left the repo, so it is replaced without asking.
        backup "$hook"
    elif [ -e "$hook" ] || [ -L "$hook" ]; then
        confirm "$hook exists. Replace it with the env-scan hook (a backup is kept)?" N || {
            ok "Left $hook alone. Run the scan by hand with: env-scan --staged"
            return 0; }
        backup "$hook"
    else
        confirm "Install a pre-commit hook that blocks commits containing secrets or blocklisted terms?" Y || {
            ok "Skipped the pre-commit hook."
            return 0; }
    fi
    mkdir -p "$hooks_dir"
    printf '%s\n' "$want" > "$hook" && chmod 755 "$hook" \
        && { ok "Installed $hook"; setup_log "HOOKS installed $hook (env-scan --staged)"; }
    [ -f "$ENV_DIR/.blocklist.local" ] \
        || info "No .blocklist.local yet, so your own terms are not checked. Format: docs/privacy.md, "Your own terms"."
}

# The pre-commit hook's text. A function so do_hooks can compare what is on
# disk with what it would write, and so stay idempotent. The folders it looks
# in besides PATH are bin_dirs of config/gu.yaml, written into the hook.
hook_body() {
    local root dirs="" dir
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    # A subshell: this file is loaded by every shell through env.sh.
    while IFS= read -r dir; do
        dirs="$dirs \"$dir\""
    done < <(source "$root/lib/gu-pkg.bash" && HOME='$HOME' gu_pkg_bin_dirs)
    cat <<'HOOK'
#!/bin/sh
# Installed by setup-env.sh (hooks step). Do not edit: it is rewritten.
#
# Refuses a commit whose staged content holds a private key, a token, an
# absolute home path, an email address, or a term from .blocklist.local.
# This repo is public; this hook is what keeps a local-only name out of it.
#
# The scanner is env-scan from the published gu package. When it cannot be
# found the commit is refused: a gate that passes without its scanner is none.
#
# Bypass for one commit (think first):  git commit --no-verify
root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
scan="$(command -v env-scan 2>/dev/null)"
HOOK
    printf 'for dir in%s; do\n' "$dirs"
    cat <<'HOOK'
    [ -n "$scan" ] && break
    [ -x "$dir/env-scan" ] && scan="$dir/env-scan"
done
if [ -z "$scan" ]; then
    echo "pre-commit: env-scan not found, so this commit cannot be scanned." >&2
    echo "  Install it: ./setup-env.sh --only gu    Commit anyway: git commit --no-verify" >&2
    exit 1
fi
exec "$scan" --repo "$root" --staged
HOOK
}

do_host() {
    step "Host paths (.env.host)"
    need_checkout || return 0
    if [ -f "$ENV_DIR/.env.host" ]; then
        ok ".env.host exists; leaving it alone"
        if [ -n "$WORK_OPT" ]; then
            local cur; cur="$(WORK='' bash -c '. "$1/.env.host" 2>/dev/null; echo "${WORK:-}"' _ "$ENV_DIR")"
            [ "$cur" = "$WORK_OPT" ] || warn "--work $WORK_OPT ignored: .env.host has WORK=$cur. Edit $ENV_DIR/.env.host to change it."
        fi
        return 0
    fi
    local W D O
    if [ -n "$WORK_OPT" ]; then W="$WORK_OPT"; ok "WORK = $W (from --work)"
    else W="$(norm_path "$(ask 'Work/projects directory (WORK)' "${WORK:-$HOME/work}")")"; fi
    D="$(ask 'Downloads directory (DL)' "$HOME/Downloads")"
    O="$(ask 'Documents directory (DOCS)' "$HOME/Documents")"
    [ -d "$W" ] || { mkdir -p "$W" && ok "Created $W"; }
    cat > "$ENV_DIR/.env.host" <<EOF
#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/.env.host
# Description: Host-specific path defaults (generated by setup-env.sh)
# -----------------------------------------------------------------------------
# Sourced by env.sh before everything else. Values already exported in your
# shell profile win over these defaults.
# -----------------------------------------------------------------------------

export WORK="\${WORK:-$W}"
export DL="\${DL:-$D}"
export DOCS="\${DOCS:-$O}"

# Editor that opens .code-workspace files from fu-open and go-<project> (macOS app name).
# Cursor is opened through cursor-ide, so it starts in IDE mode.
export EDITOR_APP="\${EDITOR_APP:-Cursor.app}"

# iCloud Drive (macOS only). Left unset elsewhere so consumers can detect it.
if [[ "\$(uname -s)" == "Darwin" ]]; then
    export iDrive="\${iDrive:-\$HOME/Library/Mobile Documents/com~apple~CloudDocs}"
    export iDOC="\${iDOC:-\$iDrive/Documents}"
    export iDownloads="\${iDownloads:-\$iDrive/Downloads}"
fi
EOF
    ok "Wrote $ENV_DIR/.env.host"
    setup_log "HOST wrote $ENV_DIR/.env.host (WORK=$W)"
}

# rc_sets_autoload RC -- 0 when RC, or the .local file it sources, already
# assigns ENV_AUTOLOAD outside a comment.
rc_sets_autoload() {
    local f
    for f in "$1" "$1.local" "$HOME/.zshrc.local" "$HOME/.bashrc.local"; do
        case "$f" in
            "$HOME/.zshrc.local") case "$1" in */.zshrc) ;; *) continue ;; esac ;;
            "$HOME/.bashrc.local") case "$1" in */.bashrc|*/.bash_profile) ;; *) continue ;; esac ;;
        esac
        grep -qE '^[^#]*(^|[^A-Za-z0-9_])ENV_AUTOLOAD=' "$f" 2>/dev/null && return 0
    done
    return 1
}

# rc_env_line RC DIR -> the line number where the statement that sources
# DIR/env.sh starts (comments do not count; DIR may be spelled with ~ or $HOME).
# Prints nothing when RC does not source it.
rc_env_line() {
    local rc="$1" full="$2/env.sh" rel=""
    [ -f "$rc" ] || return 0
    case "$full" in "$HOME"/*) rel="${full#"$HOME"/}" ;; esac
    # ENVIRON, not -v: awk would interpret backslashes in a -v value.
    _ENV_AW_FULL="$full" _ENV_AW_REL="$rel" awk '
        BEGIN { full = ENVIRON["_ENV_AW_FULL"]; rel = ENVIRON["_ENV_AW_REL"] }
        /^[[:space:]]*#/ { cont = 0; next }
        { if (!cont) start = NR; cont = ($0 ~ /(\\|&&|\|\|)[[:space:]]*$/) }
        $0 ~ /(^|[[:space:];&|])(source|\.)[[:space:]]/ &&
            (index($0, full) || (rel != "" && (index($0, "~/" rel) ||
             index($0, "$HOME/" rel) || index($0, "${HOME}/" rel)))) { print start; exit }
    ' "$rc"
}

# rc_parses RC FILE -- 0 when FILE parses in the shell RC belongs to (no shell
# to ask counts as parsing).
rc_parses() {
    local sh=bash
    case "${1##*/}" in *zsh*|.zprofile) sh=zsh ;; esac
    command -v "$sh" >/dev/null 2>&1 || return 0
    "$sh" -n "$2" >/dev/null 2>&1
}

# rc_add_autoload RC [DIR] -- put ENV_AUTOLOAD=1 above RC's line that sources
# env.sh: under the marker of setup's own block, else (a line you wrote, sourcing
# DIR/env.sh) directly above that statement. A file that already assigns it is
# left alone. The new file is written beside the old one and renamed over it.
rc_add_autoload() {
    local rc="$1" dir="${2:-}" real tmp at
    rc_sets_autoload "$rc" && return 0
    at="$(awk '$0 == "# >>> env (setup-env.sh) >>>" { print NR + 1; exit }' "$rc" 2>/dev/null)"
    if [ -z "$at" ] && [ -n "$dir" ]; then at="$(rc_env_line "$rc" "$dir")"; fi
    [ -n "$at" ] || return 0
    confirm "Add 'ENV_AUTOLOAD=1' to $rc? (projects' .env and venv load without asking)" Y || return 0
    real="$(realpath "$rc" 2>/dev/null || printf '%s' "$rc")"
    # The file behind a linked rc: a copy of the link would back up nothing.
    backup "$real"
    tmp="$real.env-tmp-$$"
    cp -p "$real" "$tmp" &&
        awk -v at="$at" 'NR == at { print "ENV_AUTOLOAD=1" } { print }
            END { if (at == NR + 1) print "ENV_AUTOLOAD=1" }' "$real" > "$tmp" &&
        { rc_parses "$rc" "$tmp" || ! rc_parses "$rc" "$real"; } &&
        mv -f "$tmp" "$real" || { rm -f "$tmp"; warn "Could not add ENV_AUTOLOAD=1 to $rc safely; it was left as it was. Add the line yourself."; return 1; }
    ok "Updated $rc"
    setup_log "SHELL added ENV_AUTOLOAD=1 to $rc"
}

# rc_drop_dotfile_blocks -- remove the dotfile-variant block older setups wrote
# into ~/.zshrc and ~/.bashrc; env.sh sources those files now. A block stays when
# that shell does not source env.sh yet, or that env.sh is older than this change
# (removing it would stop your files from loading), or when its end marker is missing. Idempotent.
rc_drop_dotfile_blocks() {
    local rc real tmp
    # Setup run from a worktree wires the main checkout, which may be behind.
    grep -qs dotfile_candidates "$ENV_LINK_DIR/env.sh" || return 0
    for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
        grep -qF "$DOTFILE_BEGIN" "$rc" 2>/dev/null || continue
        if [ -z "$(rc_env_line "$rc" "$ENV_LINK_DIR")" ]; then
            warn "Kept the old dotfile block in $rc: it does not source $ENV_LINK_DIR/env.sh yet (run the shell step)."
            continue
        fi
        real="$(realpath "$rc" 2>/dev/null || printf '%s' "$rc")"
        backup "$real"
        tmp="$real.env-tmp-$$"
        if cp -p "$real" "$tmp" &&
           awk -v b="$DOTFILE_BEGIN" -v e="$DOTFILE_END" '
               index($0, b) == 1 { inblock = 1; next }
               inblock { if (index($0, e) == 1) inblock = 0; next }
               { print }
               END { exit inblock }' "$real" > "$tmp" &&
           mv -f "$tmp" "$real"; then
            ok "Removed the old dotfile block from $rc (env.sh sources those files now)"
            setup_log "DOTFILES removed include block from $rc"
        else
            rm -f "$tmp"
            warn "Could not remove the dotfile block from $rc (no end marker?); left as it was."
        fi
    done
}

# rc_wire_env RC [VALUE] -- make RC source env.sh, with ENV_AUTOLOAD=VALUE
# (default 1; "none" adds no assignment) above the line.
rc_wire_env() {
    local RC="$1" value="${2:-1}"
    # The rc line names ENV_LINK_DIR: a line pointing into a removed worktree
    # fails the `[ -f ]` guard silently, leaving every login with no environment
    # and nothing on screen to say why.
    if [ -n "$(rc_env_line "$RC" "$ENV_LINK_DIR")" ]; then
        ok "$RC already sources env.sh"
        rc_add_autoload "$RC" "$ENV_LINK_DIR"
    elif confirm "Add 'source $ENV_LINK_DIR/env.sh' to $RC?" Y; then
        backup "$RC"
        local autoload=1
        ! rc_sets_autoload "$RC" || autoload=0
        [ "$value" != none ] || autoload=0
        {
            printf '\n# >>> env (setup-env.sh) >>>\n'
            [ "$autoload" -eq 0 ] || printf 'ENV_AUTOLOAD=%s\n' "$value"
            printf '[ -f "%s/env.sh" ] && source "%s/env.sh"\n' "$ENV_LINK_DIR" "$ENV_LINK_DIR"
            printf '# <<< env (setup-env.sh) <<<\n'
        } >> "$RC"
        ok "Updated $RC"
        setup_log "SHELL added source line for $ENV_LINK_DIR/env.sh to $RC"
    fi
}

# rc_profile_via_bashrc -- macOS bash logins read ~/.bash_profile: make it only
# source ~/.bashrc, where the env.sh lines live. Setup's older block there is
# removed once ~/.bashrc loads env.sh. A line you wrote yourself is not touched.
rc_profile_via_bashrc() {
    local bp="$HOME/.bash_profile" brc="$HOME/.bashrc" rest value real tmp
    local begin='# >>> env (setup-env.sh) >>>' end='# <<< env (setup-env.sh) <<<'
    local sources='^[^#]*(^|[[:space:];&|])(source|\.)[[:space:]].*'
    rest="$(mktemp "${TMPDIR:-/tmp}/env-profile.XXXXXX")" || return 1
    # bash_profile without setup's block.
    [ ! -f "$bp" ] || awk -v b="$begin" -v e="$end" '
        $0 == b { on = 1 } !on; $0 == e { on = 0 }' "$bp" > "$rest"
    if [ -n "$(rc_env_line "$rest" "$ENV_LINK_DIR")" ] || grep -qE "$sources"'\.(bash_)?profile' "$brc" 2>/dev/null; then
        rm -f "$rest"
        warn "$bp sources env.sh itself (or ~/.bashrc sources the profile), so it was left as it is."
        rc_wire_env "$bp"
        [ ! -f "$brc" ] || rc_wire_env "$brc"
        return
    fi
    # Keep the value you had: inside the old block, else anywhere else in the file.
    value="$(awk -v b="$begin" -v e="$end" '$0 == b { on = 1 } $0 == e { on = 0 }
        on && sub(/^ENV_AUTOLOAD=/, "") { print; exit }' "$bp" 2>/dev/null)"
    ! grep -qE '^[^#]*(^|[^A-Za-z0-9_])ENV_AUTOLOAD=' "$rest" || value=none
    [ -f "$brc" ] || : > "$brc"
    rc_wire_env "$brc" "$value"
    if [ -z "$(rc_env_line "$brc" "$ENV_LINK_DIR")" ]; then rm -f "$rest"; return 0; fi
    if ! grep -qE "$sources"'\.bashrc' "$rest"; then
        printf '\n# >>> env bashrc (setup-env.sh) >>>\n[ -f "$HOME/.bashrc" ] && source "$HOME/.bashrc"\n# <<< env bashrc (setup-env.sh) <<<\n' >> "$rest"
    fi
    if cmp -s "$rest" "$bp" 2>/dev/null; then rm -f "$rest"; ok "$bp already sources ~/.bashrc"; return 0; fi
    if ! confirm "Make $bp source ~/.bashrc?" Y; then rm -f "$rest"; return 0; fi
    real="$(realpath "$bp" 2>/dev/null || printf '%s' "$bp")"
    [ ! -f "$real" ] || backup "$real"
    tmp="$real.env-tmp-$$"
    if { [ ! -f "$real" ] || cp -p "$real" "$tmp"; } && cat "$rest" > "$tmp" && mv -f "$tmp" "$real"; then
        ok "Updated $bp"; setup_log "SHELL $bp now sources ~/.bashrc"
    else
        rm -f "$tmp"; warn "Could not update $bp; it was left as it was."
    fi
    rm -f "$rest"
}

do_shell() {
    step "Shell startup file"
    need_checkout || return 0
    local RC
    case "$(basename "${SHELL:-bash}")" in
        zsh)  RC="$HOME/.zshrc" ;;
        bash) if [ "$OS" = "Darwin" ]; then RC="$HOME/.bash_profile"; else RC="$HOME/.bashrc"; fi ;;
        *)    RC="" ; warn "Login shell ${SHELL:-?} is not bash/zsh; add 'source $ENV_LINK_DIR/env.sh' yourself." ;;
    esac
    [ -n "$RC" ] || return 0
    if [ "$RC" = "$HOME/.bash_profile" ]; then
        rc_profile_via_bashrc
    else
        rc_wire_env "$RC"
        # An interactive bash that is not a login shell (typing `bash`) reads only
        # ~/.bashrc, so it needs the line too, whatever the login shell is.
        if [ "$RC" != "$HOME/.bashrc" ] && [ -f "$HOME/.bashrc" ]; then rc_wire_env "$HOME/.bashrc"; fi
    fi
    # The dotfiles step runs before this one, so a source line added just now counts.
    rc_drop_dotfile_blocks
}

do_ssh() {
    step "SSH config"
    need_checkout || return 0
    need_installer || return 0
    local ssh_src
    ssh_src="$(env_ssh_src "$ENV_DIR")"
    if [ ! -f "$ssh_src/config" ]; then
        warn "$ssh_src/config not found; skipping SSH."
        return 0
    fi
    confirm "Set up SSH config?" Y || return 0

    # Copies, never links: ~/.ssh keeps working when this checkout moves or goes.
    ssh_install "$ENV_DIR" "$HOME/.ssh" || { warn "SSH config was not installed (see above)."; return 0; }
    install_step ssh managed

    # Your own settings live only in ~/.ssh; skel/ssh/config Includes them first, so they win.
    local USER_CONF="$HOME/.ssh/config.d/local.conf"
    if [ -f "$USER_CONF" ]; then
        ok "$USER_CONF exists; leaving it alone"
    else
        # First existing key wins as the default; the user can override it.
        local DEF_KEY="$HOME/.ssh/id_ed25519" k REMOTE_USER KEY
        for k in id_ed25519 id_rsa id_ecdsa; do
            [ -f "$HOME/.ssh/$k" ] && { DEF_KEY="$HOME/.ssh/$k"; break; }
        done
        REMOTE_USER="$(ask 'Username on your remote hosts' "${USER:-me}")"
        KEY="$(ask 'SSH private key for your remote hosts' "$DEF_KEY")"
        # The layout of local.conf lives in the env-ssh skill's script; reuse it.
        ENV_SSH_ENV_DIR="$ENV_DIR" ENV_SSH_SSH_HOME="$HOME/.ssh" \
            bash "$ENV_DIR/skel/claude/skills/env-ssh/scripts/env-ssh.sh" user-conf --user "$REMOTE_USER" --key "$KEY" --apply \
            && { ok "Wrote $USER_CONF"; setup_log "SSH wrote $USER_CONF"; }
        [ -f "${KEY/#\~/$HOME}" ] || warn "$KEY does not exist yet. Create one with: ssh-keygen -t ed25519 -C ''"
    fi

    ssh_seed_hosts
    ssh_authorize_keys
    ssh_list_leftovers "$ENV_LINK_DIR" "$HOME/.ssh"
}

# Copy skel/ssh/config.d/hosts.conf.template to ~/.ssh/config.d/hosts.conf when
# that file is missing. An existing host list is never replaced: it is yours,
# and it is never published.
ssh_seed_hosts() {
    local src dst
    src="$(env_ssh_src "$ENV_DIR")/config.d/hosts.conf.template"
    dst="$HOME/.ssh/config.d/hosts.conf"
    if [ -f "$dst" ]; then
        ok "$dst exists; leaving it alone"
        return 0
    fi
    if [ ! -f "$src" ]; then
        warn "$src not found; skipping hosts.conf."
        return 0
    fi
    mkdir -p "$HOME/.ssh/config.d" && chmod 700 "$HOME/.ssh/config.d" \
        && cp "$src" "$dst" && chmod 600 "$dst" \
        && { ok "Wrote $dst"; setup_log "SSH wrote $dst"; }
}

# With --authorize-keys, append the repo's published public keys to
# ~/.ssh/authorized_keys so this machine accepts logins signed by them.
# Off by default: it grants access, so it should never be a side effect.
#
# skel/ssh/pubkeys/ is the one place exported public keys live; scripts/export-ssh-pub.sh
# writes it. Keys under skel/ssh/*.pub are a different thing: per-machine, git-ignored,
# adopted by the env-ssh skill, and deliberately NOT authorized from here.
ssh_authorize_keys() {
    [ "${AUTH_KEYS:-0}" -eq 1 ] || return 0
    local AK="$HOME/.ssh/authorized_keys" k blob n=0
    local -a pubs=()
    for k in "$(env_ssh_src "$ENV_DIR")"/pubkeys/*.pub; do [ -e "$k" ] && pubs+=("$k"); done
    [ "${#pubs[@]}" -gt 0 ] || { warn "No skel/ssh/pubkeys/*.pub to authorize. Create them with scripts/export-ssh-pub.sh"; return 0; }
    # Default Y: you already opted in with --authorize-keys, and `confirm ... N`
    # would make the flag a no-op under -y.
    confirm "Append ${#pubs[@]} public key(s) from skel/ssh/pubkeys/ to $AK? This grants login to whoever holds the matching private keys." Y || {
        ok "Skipped authorized_keys."; return 0; }
    touch "$AK" 2>/dev/null || { warn "Cannot write $AK."; return 0; }
    for k in "${pubs[@]}"; do
        blob="$(awk 'NF>=2 {print $2; exit}' "$k")"
        [ -n "$blob" ] || { warn "$(basename "$k") is not a public key; skipping."; continue; }
        if grep -qF "$blob" "$AK" 2>/dev/null; then
            ok "$(basename "$k") already authorized"
        else
            cat "$k" >> "$AK" && { n=$((n+1)); ok "Authorized $(basename "$k")"; setup_log "SSH authorized $(basename "$k")"; }
        fi
    done
    chmod 600 "$AK"
    [ "$n" -eq 0 ] || info "$n key(s) added to $AK"
}

# ~/.claude as a link into the checkout's claude/ folder was the layout of older
# setups. Make it a real folder holding the same files (projects/, your
# CLAUDE.md and the rest included). Returns 1 when it stays linked, so nothing
# is then copied into the repo through it.
claude_home_real() {
    local home="$HOME/.claude"
    if [ -L "$home" ] && link_is_env "$home" "$ENV_DIR/skel/claude"; then
        if confirm "~/.claude is a link to $(readlink "$home"). Make it a real folder holding the same files? (Quit Claude Code first.)" N; then
            install_unlink_dir "$home"
        else
            warn "~/.claude still links into the repo, so it was left alone. When Claude Code is closed: $ENV_DIR/setup-env.sh --only claude"
            return 1
        fi
    elif [ -d "$home.env-ready" ]; then
        install_unlink_dir "$home"
    fi
}

do_claude() {
    step "Claude Code settings and skills"
    need_checkout || return 0
    need_installer || return 0
    # Copies of skel/claude/settings.json, skel/claude/skills/ and the optional rule
    # (config/install.yaml). The gu skills are not here: they come from the gu
    # plugin (the gu step).
    local CLAUDE_HOME="$HOME/.claude"
    claude_home_real || return 0
    if confirm "Copy Claude Code settings.json and skills from the repo into ~/.claude?" Y; then
        claude_prune_skill_links "$CLAUDE_HOME/skills"
        install_step claude managed
    fi

    # A starter for your own working preferences. Only when you have none, and only if you
    # say yes (default no), so it never changes how Claude behaves on an existing machine.
    local TPL="$ENV_DIR/skel/claude/CLAUDE.md.example"
    if [ -f "$TPL" ] && [ ! -e "$CLAUDE_HOME/CLAUDE.md" ] && [ ! -L "$CLAUDE_HOME/CLAUDE.md" ]; then
        if confirm "Install a starter ~/.claude/CLAUDE.md (your working preferences for Claude; edit it afterwards)?" N; then
            mkdir -p "$CLAUDE_HOME" && cp "$TPL" "$CLAUDE_HOME/CLAUDE.md" && { ok "Installed ~/.claude/CLAUDE.md from skel/claude/CLAUDE.md.example"; setup_log "CLAUDE installed ~/.claude/CLAUDE.md from the example"; }
        fi
    fi

    # Claude Code loads every .md in ~/.claude/rules, so the file being there IS
    # the switch. Default no, and a run that cannot ask leaves it off.
    install_step claude optin
}

# The published gu package: the gu command and tools, and the /gu-* skills.
do_gu() {
    step "gu (git utils) from its published package"
    need_checkout || return 0
    # shellcheck source=gu-pkg.bash
    source "$ENV_DIR/lib/gu-pkg.bash"
    gu_pkg_install
}

# Skill links that setup-env.sh made into this repo and that now point at
# nothing, such as the gu-* skills that moved to the gu plugin. Only a dangling
# link whose target is under this repo's skills folder, old or new, is removed.
claude_prune_skill_links() {
    local skills="$1" link target
    for link in "$skills"/*; do
        [ -L "$link" ] && [ ! -e "$link" ] || continue
        target="$(readlink "$link")"
        case "$target" in
            "$ENV_LINK_DIR/claude/skills/"*|"$ENV_LINK_DIR/skel/claude/skills/"*)
                rm -f "$link" && { ok "Removed the dead skill link $link"; setup_log "UNLINK $link (was -> $target)"; } ;;
        esac
    done
}

do_cursor() {
    step "Cursor settings and IDE mode"
    need_checkout || return 0
    if [ ! -x "$ENV_DIR/bin/cursor-sync" ]; then
        warn "$ENV_DIR/bin/cursor-sync not found; skipping Cursor."
    elif [ -d /Applications/Cursor.app ] || [ -d "$HOME/Applications/Cursor.app" ] || have cursor; then
        if confirm "Copy Cursor's settings.json from the repo's cursor/ folder and install its extensions?" Y; then
            # Without --force it leaves a differing settings.json alone (or asks, with a terminal).
            if "$ENV_DIR/bin/cursor-sync" apply; then setup_log "CURSOR ran cursor-sync apply"
            else warn "cursor-sync left something alone (see above)."; fi
        fi
        if [ "$("$ENV_DIR/bin/cursor-ide" --check 2>/dev/null)" = "agent" ]; then
            warn "Cursor will start in Agents mode. Quit Cursor, then run 'cursor' (the cursor-ide alias) to switch it to IDE mode."
        fi
    else
        warn "Cursor is not installed; skipping. Install it (macOS: env-install cursor), then re-run this script."
    fi
    # After the copy, so a settings.json just written from the repo already has
    # the key, and a copy the user kept still gets it.
    editor_terminal_setup
}

# The dotfile variants. bash and zsh load them from env.sh, so this removes the
# block older setups wrote, refreshes the csh one, and says what will be loaded.
# csh_rc_block RC -> the block for ~/.cshrc: ENV_AUTOLOAD and one source line.
# A value you changed inside the block is kept; one you set elsewhere wins, so
# the block then leaves it out.
csh_rc_block() {
    local rc="$1" value code
    value="$(awk -v b="$DOTFILE_BEGIN" -v e="$DOTFILE_END" '
        index($0, b) == 1 { on = 1 } index($0, e) == 1 { on = 0 }
        on && $1 == "setenv" && $2 == "ENV_AUTOLOAD" { print $3; exit }' "$rc" 2>/dev/null)"
    if awk -v b="$DOTFILE_BEGIN" -v e="$DOTFILE_END" '
            index($0, b) == 1 { on = 1 } !on; index($0, e) == 1 { on = 0 }' \
            "$rc" "$rc.local" 2>/dev/null | grep -qE '^[[:space:]]*setenv[[:space:]]+ENV_AUTOLOAD([[:space:]]|$)'; then
        value=none
    fi
    code="$(env_config_dir)/dotfiles.csh"
    case "$code" in "$HOME"/*) code="\$HOME/${code#"$HOME"/}" ;; esac
    printf '%s\n' "$DOTFILE_BEGIN"
    [ "$value" = none ] || printf 'setenv ENV_AUTOLOAD %s\n' "${value:-1}"
    printf 'if ( -f "%s" ) source "%s"\n' "$code" "$code"
    printf '%s\n' "$DOTFILE_END"
}

# The dotfile variants, loaded from the config folder. bash and zsh load them from
# env.sh, so this removes the block older setups wrote, writes the csh code, and
# says what will be loaded.
do_dotfile_include() {
    local rc="$HOME/.cshrc" state n_src=0 n_skip=0 st path dir code
    dir="$(env_config_dir)"
    mkdir -p "$dir" 2>/dev/null || { warn "$dir could not be created; skipping."; return 1; }
    rc_drop_dotfile_blocks
    if [ -f "$rc" ]; then
        code="$dir/dotfiles.csh"
        # Code first, then the line that sources it; each is replaced by a rename.
        if dotfile_block > "$code.tmp-$$" && mv -f "$code.tmp-$$" "$code"; then
            state="$(csh_rc_block "$rc" | upsert_block "$rc" "$DOTFILE_BEGIN" "$DOTFILE_END" '.cshrc.local')"
        else
            rm -f "$code.tmp-$$"; state=failed
        fi
        case "$state" in
            added)     ok "Added the source line for $code to $rc"; setup_log "DOTFILES added include block to $rc" ;;
            updated)   ok "Refreshed the block in $rc"; setup_log "DOTFILES refreshed include block in $rc" ;;
            unchanged) ok "$rc dotfile-variant block is current" ;;
            *)         warn "Could not update $rc; it was left as it was." ;;
        esac
    fi
    # Files an older setup loaded from $HOME. Never moved for you: some hold secrets.
    while IFS='|' read -r st path; do
        [ "$st" = source ] || continue
        warn "No longer loaded: $path. To load it, move it: mv '$path' '$dir/'"
    done <<EOF
$(dotfile_candidates "$HOME")
EOF

    # Say what those globs actually match on this machine, so the block is never
    # a promise the user has to go and verify.
    while IFS='|' read -r st path; do
        [ -n "$st" ] || continue
        case "$st" in
            source)  n_src=$((n_src + 1)) ;;
            debris)  ;;
            skip:*)  n_skip=$((n_skip + 1)); warn "Not sourced: ${path/#$HOME/~} (${st#skip:})" ;;
        esac
    done <<EOF
$(dotfile_candidates)
EOF
    if [ "$n_src" -gt 0 ]; then
        ok "$n_src dotfile variant(s) will be sourced; env-doctor lists them"
    else
        info "No dotfile variants in $(env_config_dir) yet. Create .alias (or .exports, .functions ...) there and it is picked up."
    fi
    [ "$n_skip" -eq 0 ] || info "Patterns live in DOTFILE_* in $ENV_DIR/config/env.conf; re-run --only dotfiles after editing them."
}

do_dotfiles() {
    step "Dotfiles (shell rc, vim, git)"
    need_checkout || return 0
    need_installer || return 0

    # Portable rc files (config/install.yaml). Each one sources its own
    # ~/.<name>.local last, which is where employer/machine settings go. The
    # "managed" entry is env's own copy of the aliases, so it is not asked about.
    install_step dotfiles "managed offer"

    do_dotfile_include

    # vimrc: only when you say so, and never over one of your own.
    install_step dotfiles optin

    # gitconfig: written once from the template, never edited afterwards. Needs your
    # identity, so it is skipped without a terminal (-y).
    local GITCFG="$HOME/.gitconfig" TPL="$ENV_DIR/skel/dotfiles/gitconfig.template" GN GE
    if [ ! -f "$TPL" ]; then
        warn "$TPL not found; skipping git."
    elif [ -e "$GITCFG" ] || [ -L "$GITCFG" ]; then
        ok "~/.gitconfig exists; leaving it alone (skel/dotfiles/gitconfig.template shows per-employer includeIf)"
    elif confirm "Create ~/.gitconfig from skel/dotfiles/gitconfig.template (asks your name and email)?" N; then
        GN="$(ask 'Your name for git commits' '')"
        GE="$(ask 'Your email for git commits' '')"
        if [ -z "$GN" ] || [ -z "$GE" ]; then
            warn "Name and email are both needed; ~/.gitconfig not created."
        else
            # git config values: quote them and escape \ and " so any name or email stays valid
            GN="${GN//\\/\\\\}"; GN="\"${GN//\"/\\\"}\""
            GE="${GE//\\/\\\\}"; GE="\"${GE//\"/\\\"}\""
            # Plain-text replacement via awk ENVIRON (sub() would treat '&' in a name as "the match")
            GN="$GN" GE="$GE" awk 'function rep(s, from, to,   i) { i = index(s, from); return i ? substr(s, 1, i - 1) to substr(s, i + length(from)) : s }
                { print rep(rep($0, "YOUR NAME", ENVIRON["GN"]), "YOUR_WORK_EMAIL", ENVIRON["GE"]) }' "$TPL" > "$GITCFG.tmp-$$" \
                && mv "$GITCFG.tmp-$$" "$GITCFG" && { ok "Created ~/.gitconfig"; setup_log "DOTFILES created ~/.gitconfig from the template"; }
        fi
    else
        ok "Skipped git."
    fi
}

# DESTRUCTIVE_TOOLS: the tools a reinstall cannot rebuild without throwing away
# something the user cannot get back. Each installer guards itself with
# need_destructive (tools/lib.sh); this list is only here so the confirmation can
# say what is at stake BEFORE anything runs.
DESTRUCTIVE_TOOLS=" homebrew pyenv python nvm oh_my_zsh "

# confirm_destructive: the bold-red last word before a reinstall moves real
# directories aside. Exit 0 (and the caller adds --allow-destructive) only on an
# explicit "yes". See confirm_danger: -y and no terminal both mean no.
confirm_destructive() {
    local t n=0
    for t in "${INSTALL_ORDER[@]}"; do
        case "$DESTRUCTIVE_TOOLS" in *" $t "*) ;; *) n=$((n + 1)) ;; esac
    done
    confirm_danger \
        "" \
        "  A reinstall rebuilds these from scratch:" \
        "    ~/.pyenv      moved aside; every Python you have built is rebuilt (slow)" \
        "    ~/.nvm        moved aside; every Node version is reinstalled" \
        "    ~/.oh-my-zsh  moved aside; custom/ is copied back" \
        "    Homebrew      a Brewfile is saved first; asks for your password" \
        "  Nothing is deleted: each one is moved to <path>.bak-<timestamp> and left there." \
        "  The other $n tools are only reinstalled by brew, which costs nothing." \
        ""
}

# pick_tools: numbered menu of every dev tool with its state on this machine.
# Prints "<mode>[ +destructive] <name>..." (space-separated) on stdout; the menu
# itself goes to stderr, so the caller can capture the answer with $( ).
# Accepts m, u, a, 0/none/Enter, and still numbers and names for one-off work.
# Returns 1 on a bad entry.
pick_tools() {
    local t i=0 state ans w n out="" mode=install miss=0 have=0 dest=""
    local -a names=()
    for t in "${INSTALL_ORDER[@]}"; do
        names+=("$t")
        if tool_present "$t"; then have=$((have + 1)); else miss=$((miss + 1)); fi
    done
    {
        echo ""
        echo "  Dev tools (state is as found on this machine):"
        for t in "${names[@]}"; do
            i=$((i + 1))
            if tool_present "$t"; then state="installed ($(tool_version "$t"))"; else state="missing"; fi
            printf '    %2d) %-10s %s\n' "$i" "$t" "$state"
        done
        echo ""
        echo "  Options:"
        printf '    %-8s %s\n' "m"    "install missing only ($miss missing)"
        printf '    %-8s %s\n' "u"    "update all installed tools ($have installed)"
        printf '    %-8s %s\n' "a"    "reinstall all tools (${#names[@]}; asks again first)"
        printf '    %-8s %s\n' "0"    "none (also 'none' or Enter)"
        printf '    %-8s %s\n' "1-${#names[@]}" "or names: install just those"
    } >&2
    ans="$(ask "Pick" "0")"
    # m, u, a and 0 are whole answers. Mixed with a list ("u 3") they would mean
    # two things at once, so that is an error rather than a guess.
    local words=0 letters=0
    for w in $ans; do
        words=$((words + 1))
        case "$w" in m|u|a|0|none|missing|installed|all) letters=$((letters + 1)) ;; esac
    done
    if [ "$letters" -gt 0 ] && [ "$words" -gt 1 ]; then
        err "m, u, a and 0 are whole answers: use one on its own, or list numbers and names instead."
        return 1
    fi
    if [ "$letters" -eq 1 ]; then
        case "$ans" in
            m|missing)   mode=install;   for t in "${names[@]}"; do tool_present "$t" || out="$out $t"; done ;;
            u|installed) mode=update;    for t in "${names[@]}"; do tool_present "$t" && out="$out $t"; done ;;
            a|all)       mode=reinstall; out=" ${names[*]}"
                         if confirm_destructive; then dest=" +destructive"
                         else warn "Leaving${DESTRUCTIVE_TOOLS% } alone; they are listed as skipped at the end."; fi ;;
            0|none)      out="" ;;
        esac
        echo "$mode$dest$out"
        return 0
    fi
    for w in $ans; do
        case "$w" in
            *[!0-9]*)
                case " ${names[*]} " in
                    *" $w "*) out="$out $w" ;;
                    *) err "Unknown tool: $w" ; return 1 ;;
                esac ;;
            *)
                n=$w
                if [ "$n" -ge 1 ] && [ "$n" -le "${#names[@]}" ]; then out="$out ${names[$((n - 1))]}"
                else err "No tool number $n (1-${#names[@]})"; return 1; fi ;;
        esac
    done
    # A named or numbered pick always means install, so choosing a tool that is
    # already there stays the no-op it has always been. Use u or a to move it.
    echo "install$out"
}

# resolve_tools_sel LIST: expand the keywords in --tools into real tool names.
# "missing", "installed" and "all" are what the m, u and a menu options pick, so
# a scripted run can ask for exactly the same thing. Names pass through.
# Prints the names; returns 1 and names the offender on anything unknown.
resolve_tools_sel() {
    local w t out=""
    for w in $1; do
        case "$w" in
            all)       out="$out ${INSTALL_ORDER[*]}" ;;
            missing)   for t in "${INSTALL_ORDER[@]}"; do tool_present "$t" || out="$out $t"; done ;;
            installed) for t in "${INSTALL_ORDER[@]}"; do tool_present "$t" && out="$out $t"; done ;;
            *) case " ${INSTALL_ORDER[*]} " in
                   *" $w "*) out="$out $w" ;;
                   *) err "Unknown tool '$w' in --tools (choose from: ${INSTALL_ORDER[*]}, or all, missing, installed)."; return 1 ;;
               esac ;;
        esac
    done
    printf '%s\n' "$out"
}

# Dev tools (tools/): choose tools and a mode by menu (a terminal, no -y), by
# --tools LIST [--tools-mode MODE], or not at all. install mode leaves a tool
# that is already present alone; update and reinstall move it. A tool that
# cannot do the mode it was given is reported as skipped, with the commands to
# do it by hand. Every change is logged to setup-env.log (see setup_log).
do_tools() {
    step "Dev tools (tools/)"
    need_checkout || return 0
    local f="$ENV_DIR/tools/install.sh" sel="" t mode="$TOOLS_MODE" dest="$TOOLS_DESTRUCTIVE"
    if [ ! -x "$f" ]; then warn "$f not found; skipping."; return 0; fi
    # detect.sh gives INSTALL_ORDER, tool_present and tool_version (see tools/detect.sh).
    # shellcheck source=../tools/detect.sh
    . "$ENV_DIR/tools/detect.sh" || { warn "$ENV_DIR/tools/detect.sh did not load; skipping tools."; return 0; }
    if [ -n "$TOOLS_SEL" ]; then
        sel="$(resolve_tools_sel "$TOOLS_SEL")" || { warn "No tools installed."; return 0; }
    elif [ "$HAVE_TTY" -eq 1 ] && [ "$ASSUME_YES" -eq 0 ]; then
        if ! sel="$(pick_tools)"; then warn "Could not read that choice; no tools installed. Re-run to pick again."; return 0; fi
        # pick_tools answers "<mode>[ +destructive] <name>...": take the mode off
        # the front, and the tools are what is left.
        mode="${sel%% *}"
        case "$sel" in *" "*) sel="${sel#* }" ;; *) sel="" ;; esac
        case "$sel" in "+destructive"*) dest=1; sel="${sel#+destructive}" ;; esac
    else
        "$f" --list
        ok "No tools chosen. Pick them with --tools LIST (e.g. --tools gh,pyenv or --tools missing),"
        ok "add --tools-mode update or reinstall, or run in a terminal to choose from a menu."
        setup_log "TOOLS none chosen"
        return 0
    fi
    if [ -z "${sel// /}" ]; then ok "No tools chosen."; setup_log "TOOLS none chosen"; return 0; fi
    local -a args=(--mode "$mode")
    [ "$dest" -eq 1 ] && args+=(--allow-destructive)
    for t in $sel; do args+=(--tool "$t"); done
    setup_log "TOOLS chosen (mode=$mode destructive=$dest):$sel"
    if "$f" "${args[@]}" -y; then ok "Tools done."
    else warn "Some tools failed (see above)."; fi
}

do_shortcuts() {
    step "Desktop shortcuts for the projects in \$WORK"
    need_checkout || return 0
    if [ ! -x "$ENV_DIR/bin/create-work-shortcuts" ]; then
        warn "$ENV_DIR/bin/create-work-shortcuts not found; skipping."
        return 0
    fi
    # .env.host (host step) is where WORK lives; read it the same way env.sh does.
    local SC_WORK SC_DESK="$HOME/Desktop"
    SC_WORK="$(WORK="${WORK_OPT:-${WORK:-}}" bash -c '[ -f "$1/.env.host" ] && . "$1/.env.host"; echo "${WORK:-}"' _ "$ENV_DIR")"
    if [ -z "$SC_WORK" ] || [ ! -d "$SC_WORK" ]; then
        warn "Work directory '${SC_WORK:-unset}' not found; skipping."
    elif [ ! -d "$SC_DESK" ]; then
        ok "No Desktop folder here (headless host?); skipping."
    elif confirm "Create a .code-workspace shortcut on the Desktop for each directory in $SC_WORK?" N; then
        # Never touches hand-made files; add --adopt yourself to take them over.
        if WORK="$SC_WORK" "$ENV_DIR/bin/create-work-shortcuts"; then setup_log "SHORTCUTS ran create-work-shortcuts for $SC_WORK"
        else warn "create-work-shortcuts reported a problem (see above)."; fi
    else
        ok "Skipped. Run 'create-work-shortcuts' (alias wsc) any time."
    fi
}

do_doctor() {
    step "Health report"
    need_checkout || return 0
    if [ -x "$ENV_DIR/bin/env-doctor" ]; then
        BU="$ENV_DIR" "$ENV_DIR/bin/env-doctor" || true
    else
        warn "$ENV_DIR/bin/env-doctor not found; skipping."
    fi
}

# entry is setup-env.sh (its header is what --help prints). The rest are its args.
setup_env_main() {
    SETUP_ENTRY="$1"
    shift

    ENV_REPO_SET="${ENV_REPO:-}"

    # Repo coordinates come from env.conf next to setup-env.sh, so there is one
    # place to change them when you fork. An environment variable still wins.
    # bootstrap.sh runs before any clone exists and so keeps its own default;
    # tests/check-helper-drift.sh asserts the two agree.
    ENV_CONF=""
    if [ -n "$SETUP_ENTRY" ] && [ -f "$SETUP_ENTRY" ]; then
        _ec_dir="$(cd "$(dirname "$SETUP_ENTRY")" && pwd)"
        [ -f "$_ec_dir/config/env.conf" ] && ENV_CONF="$_ec_dir/config/env.conf"
        unset _ec_dir
    fi
    _ec_repo="$(env_conf_get ENV_REPO "$ENV_CONF")"
    _ec_branch="$(env_conf_get ENV_BRANCH "$ENV_CONF")"
    _ec_upstream="$(env_conf_get ENV_UPSTREAM "$ENV_CONF")"
    ENV_REPO="${ENV_REPO:-${_ec_repo:-amit-varde/env}}"
    ENV_BRANCH="${ENV_BRANCH:-${_ec_branch:-main}}"
    [ -n "${ENV_UPSTREAM:-}" ] || ENV_UPSTREAM="${_ec_upstream:-}"
    unset _ec_repo _ec_branch _ec_upstream
    WORK_OPT=""
    ASSUME_YES=0
    AUTH_KEYS=0
    ONLY=""
    SKIP=""
    TOOLS_SEL=""
    TOOLS_MODE=install
    TOOLS_DESTRUCTIVE=0
    STAMP="$(date +%Y%m%d-%H%M%S)"
    OS="$(uname -s)"
    # dotfiles runs BEFORE shell on purpose: it may write ~/.zshrc from the
    # template, and shell then appends its source block to that file.
    STEPS="prereqs repo hooks host dotfiles shell ssh claude gu cursor tools shortcuts doctor"
    STEP_N=0
    if [ -t 1 ]; then
        C_B=$'\033[1m'; C_0=$'\033[0m'
    else
        C_B=""; C_0=""
    fi
    HAVE_TTY=0
    if [ -r /dev/tty ] && { : </dev/tty; } 2>/dev/null; then HAVE_TTY=1; fi

    while [ $# -gt 0 ]; do
        case "$1" in
            -y|--yes) ASSUME_YES=1 ;;
            --authorize-keys) AUTH_KEYS=1 ;;
            -d|--dir)  [ $# -ge 2 ] || die "--dir needs a path"; ENV_DIR="$(norm_path "$2")"; shift ;;
            -w|--work) [ $# -ge 2 ] || die "--work needs a path"; WORK_OPT="$(norm_path "$2")"; shift ;;
            --only)    [ $# -ge 2 ] || die "--only needs a list"; ONLY="$(echo "$2" | tr ',' ' ')"; shift ;;
            --skip)    [ $# -ge 2 ] || die "--skip needs a list"; SKIP="$(echo "$2" | tr ',' ' ')"; shift ;;
            --tools)   [ $# -ge 2 ] || die "--tools needs a list of tool names"; TOOLS_SEL="$(echo "$2" | tr ',' ' ')"; shift ;;
            --tools-mode) [ $# -ge 2 ] || die "--tools-mode needs install, update or reinstall"
                       case "$2" in install|update|reinstall) TOOLS_MODE="$2" ;;
                           *) die "--tools-mode must be install, update or reinstall (got '$2')" ;; esac; shift ;;
            --allow-destructive) TOOLS_DESTRUCTIVE=1 ;;
            --list-steps) echo "$STEPS" | tr ' ' '\n'; exit 0 ;;
            -h|--help) awk '/^# -----/{n++; next} n==2 && /^#/{sub(/^# ?/,""); print} n>=3{exit}' \
                           "$SETUP_ENTRY" 2>/dev/null || echo "See the header of setup-env.sh"; exit 0 ;;
            *) die "Unknown option: $1 (try --help)" ;;
        esac
        shift
    done
    for s in $ONLY $SKIP; do
        case " $STEPS " in *" $s "*) ;; *) die "Unknown step '$s'. Steps: $STEPS" ;; esac
    done

    # ENV_DIR: --dir, else $ENV_DIR, else <work>/env (work from --work, $WORK, or ~/work).
    if [ -z "${ENV_DIR:-}" ]; then ENV_DIR="${WORK_OPT:-${WORK:-$HOME/work}}/env"; fi

    # If this script lives in a checkout of the repo, use that checkout.
    # -e, not -d: in a git worktree .git is a FILE pointing at the common dir,
    # and this repo's own worktree flow (gu worktree, docs/worktree-flow.md)
    # means setup-env.sh is often run from one.
    if [ -n "$SETUP_ENTRY" ] && [ -f "$SETUP_ENTRY" ]; then
        SCRIPT_DIR="$(cd "$(dirname "$SETUP_ENTRY")" && pwd)"
        if [ -f "$SCRIPT_DIR/env.sh" ] && [ -e "$SCRIPT_DIR/.git" ]; then ENV_DIR="$SCRIPT_DIR"; fi
    fi
    ENV_DIR="$(norm_path "$ENV_DIR")"
    # ENV_LINK_DIR is what the things this script leaves in $HOME name: the
    # `source <repo>/env.sh` line in your rc file. That has to outlive the
    # checkout that made it, so it is the repo's MAIN worktree even when this
    # script runs from a linked one (see main_checkout). ENV_DIR stays the
    # checkout being set up: every read of a repo file, the files copied into
    # $HOME included, comes from there.
    ENV_LINK_DIR="$(main_checkout "$ENV_DIR")"
    # The bin/ scripts trust $BU (set by env.sh) to find their repo. Point it at the repo
    # being set up, not at whatever an older install left in the environment.
    export BU="$ENV_DIR"
    # In an existing clone (a fork, say), name the repo it really comes from.
    if [ -z "${ENV_REPO_SET:-}" ] && [ -d "$ENV_DIR/.git" ]; then
        _o="$(git -C "$ENV_DIR" remote get-url origin 2>/dev/null | sed -E 's#^(https://[^/]+/|git@[^:]+:|ssh://git@[^/]+/)##; s#\.git$##')"
        [ -n "$_o" ] && ENV_REPO="$_o"
    fi

    printf '%sEnvironment setup%s  (%s, repo %s -> %s)\n' "$C_B" "$C_0" "$OS" "$ENV_REPO" "$ENV_DIR"
    [ "$HAVE_TTY" -eq 0 ] && warn "No terminal for prompts: using defaults for every question."
    if [ "$ENV_LINK_DIR" != "$ENV_DIR" ]; then
        warn "This is a linked worktree. Files are copied from it ($ENV_DIR), and the rc source line names the main checkout $ENV_LINK_DIR, so it survives this worktree being removed."
    fi
    local _left
    for _left in setup-env.log setup-env.manifest; do
        env_state_file "$_left" >/dev/null
        [ ! -f "$HOME/.$_left" ] || warn "$HOME/.$_left is still there beside ${XDG_CONFIG_HOME:-$HOME/.config}/env/$_left; setup left both (merge or delete it)."
    done
    setup_log "SETUP start: repo=$ENV_DIR rc=$ENV_LINK_DIR only=${ONLY:-all} skip=${SKIP:-none} tools=${TOOLS_SEL:-none}"

    for s in $STEPS; do
        step_enabled "$s" && "do_$s"
    done

    # Refresh the tool manifest (setup-env.manifest) from what is installed now.
    if [ -f "$ENV_DIR/tools/detect.sh" ] && . "$ENV_DIR/tools/detect.sh" && manifest_write; then
        ok "Tool manifest: $(manifest_path)"
        setup_log "MANIFEST written: $(manifest_path)"
    fi
    setup_log "SETUP done"

    step "Done"
    echo "  Open a new terminal, or run:  source $ENV_DIR/env.sh"
    echo "  Re-run this script any time; it only changes what is missing."
}
