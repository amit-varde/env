#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-editor-terminal.sh
# Description: setup applies Cursor and VS Code layout defaults
# -----------------------------------------------------------------------------
# What is proved here, against a throwaway HOME and User folders:
#   - a missing settings.json is created with the key
#   - an existing file keeps its other keys and its comments
#   - {} stays valid JSON
#   - a key set to view is changed to editor, with a backup
#   - a file that already has editor is left alone
#   - a link is left alone
#   - setup-env.sh --only cursor -y applies the same change
#   - a second run changes nothing
#
# CURSOR_USER_DIR and VSCODE_USER_DIR keep this off the real editor folders.
# A fake cursor command stands in so cursor-sync does not install extensions.
#
# Usage: tests/test-editor-terminal.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check conditions are evaluated by check()
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/editor-terminal-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
T="$(cd "$T" && pwd -P)"
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
has_editor() { grep -q '"terminal.integrated.defaultLocation": "editor"' "$1"; }

command -v python3 >/dev/null 2>&1 || { echo "python3 is required" >&2; exit 1; }

export HOME="$T/home"
mkdir -p "$HOME"
export BU="$REPO" ASSUME_YES=1 HAVE_TTY=0
export CURSOR_USER_DIR="$T/cursor User" VSCODE_USER_DIR="$T/code User"
export SETUP_ENV_LOG="$T/setup-env.log"
mkdir -p "$CURSOR_USER_DIR" "$VSCODE_USER_DIR" "$T/bin"
cd "$T" || exit 1
case "$CURSOR_USER_DIR:$VSCODE_USER_DIR" in
  "$T"/*:"$T"/*) ;;
  *) echo "User folders must stay under $T" >&2; exit 1 ;;
esac

# Fake cursor: cursor-sync apply lists and installs extensions through it.
cat > "$T/bin/cursor" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --list-extensions) exit 0 ;;
  --install-extension) exit 0 ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$T/bin/cursor"
export CURSOR_CLI="$T/bin/cursor"
export PATH="$T/bin:$PATH"

# shellcheck source=../lib/common.bash
source "$REPO/lib/common.bash"

if [ "$(cursor_os)" = mac ]; then
  TERM_SHORTCUT_KEY=cmd+t
  AI_SHORTCUT_KEY=ctrl+cmd+i
else
  TERM_SHORTCUT_KEY=ctrl+t
  AI_SHORTCUT_KEY=ctrl+alt+i
fi

echo "editing one settings file"
missing="$VSCODE_USER_DIR/settings.json"
editor_set_terminal_editor "$missing" "VS Code" >/dev/null
check "a missing file is created" 'has_editor "$missing"'
check "the created file is an object" 'python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$missing"'

printf '%s\n' '{' '    // keep me' '    "files.autoSave": "off"' '}' > "$VSCODE_USER_DIR/settings.json"
editor_set_terminal_editor "$VSCODE_USER_DIR/settings.json" "VS Code" >/dev/null
check "an existing file gets the key" 'has_editor "$VSCODE_USER_DIR/settings.json"'
check "other keys stay" 'grep -q "files.autoSave" "$VSCODE_USER_DIR/settings.json"'
check "comments stay" 'grep -q "keep me" "$VSCODE_USER_DIR/settings.json"'
check "the change is backed up" 'ls "$VSCODE_USER_DIR"/settings.json.bak-* >/dev/null'

printf '%s\n' '{}' > "$VSCODE_USER_DIR/settings.json"
editor_set_terminal_editor "$VSCODE_USER_DIR/settings.json" "VS Code" >/dev/null
check "an empty object stays valid JSON" 'python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"terminal.integrated.defaultLocation\"]==\"editor\"" "$VSCODE_USER_DIR/settings.json"'

printf '%s\n' '{' '    "terminal.integrated.defaultLocation": "view"' '}' > "$VSCODE_USER_DIR/settings.json"
editor_set_terminal_editor "$VSCODE_USER_DIR/settings.json" "VS Code" >/dev/null
check "view is changed to editor" 'has_editor "$VSCODE_USER_DIR/settings.json" && ! grep -q "\"view\"" "$VSCODE_USER_DIR/settings.json"'

before="$(cat "$VSCODE_USER_DIR/settings.json")"
editor_set_terminal_editor "$VSCODE_USER_DIR/settings.json" "VS Code" >/dev/null
check "a file that already has editor is unchanged" '[ "$(cat "$VSCODE_USER_DIR/settings.json")" = "$before" ]'

printf '%s\n' '{' '    "mine": true' '}' > "$T/real.json"
rm -f "$VSCODE_USER_DIR/settings.json"
ln -s "$T/real.json" "$VSCODE_USER_DIR/settings.json"
editor_set_terminal_editor "$VSCODE_USER_DIR/settings.json" "VS Code" >/dev/null
check "a link is left alone" '[ -L "$VSCODE_USER_DIR/settings.json" ] && grep -q mine "$T/real.json" && ! has_editor "$T/real.json"'
rm -f "$VSCODE_USER_DIR/settings.json"

echo "keeping other keybindings"
printf '%s\n' '[' '    {"key": "shift+enter", "command": "workbench.action.terminal.sendSequence"},' "    {\"key\": \"$TERM_SHORTCUT_KEY\", \"command\": \"workbench.action.terminal.new\"}" ']' > "$VSCODE_USER_DIR/keybindings.json"
editor_set_terminal_keybinding "$VSCODE_USER_DIR/keybindings.json" "VS Code" >/dev/null
check "an existing unrelated binding stays" 'grep -q shift+enter "$VSCODE_USER_DIR/keybindings.json"'
check "terminal.new on the shortcut becomes a pinned editor terminal" 'grep -q createTerminalEditor "$VSCODE_USER_DIR/keybindings.json" && ! grep -q "workbench.action.terminal.new" "$VSCODE_USER_DIR/keybindings.json" && grep -q "$TERM_SHORTCUT_KEY" "$VSCODE_USER_DIR/keybindings.json"'

echo "setup-env.sh --only cursor"
printf '%s\n' '{' '    "editor.fontSize": 14' '}' > "$VSCODE_USER_DIR/settings.json"
printf '%s\n' '{' '    "mine": true' '}' > "$CURSOR_USER_DIR/settings.json"
out="$(bash "$REPO/setup-env.sh" -y --only cursor </dev/null 2>&1)"; rc=$?
check "setup-env.sh exits 0" '[ "$rc" -eq 0 ]'
check "VS Code settings get the key" 'has_editor "$VSCODE_USER_DIR/settings.json"'
check "VS Code keeps its other key" 'grep -q "editor.fontSize" "$VSCODE_USER_DIR/settings.json"'
check "a Cursor settings file that differs from the repo still gets the key" 'has_editor "$CURSOR_USER_DIR/settings.json" && grep -q mine "$CURSOR_USER_DIR/settings.json"'
check "the repo baseline has the key" 'has_editor "$REPO/skel/cursor/settings.json"'
check "VS Code hides the minimap" 'grep -q "\"editor.minimap.enabled\": false" "$VSCODE_USER_DIR/settings.json"'
check "VS Code turns preview tabs off" 'grep -q "\"workbench.editor.enablePreview\": false" "$VSCODE_USER_DIR/settings.json"'
check "VS Code starts with no editor" 'grep -q "\"workbench.startupEditor\": \"none\"" "$VSCODE_USER_DIR/settings.json"'
check "VS Code autosaves" 'grep -q "\"files.autoSave\": \"afterDelay\"" "$VSCODE_USER_DIR/settings.json"'
check "VS Code opens Markdown as preview" 'grep -q "vscode.markdown.preview.editor" "$VSCODE_USER_DIR/settings.json"'
check "VS Code formats on save" 'grep -q "\"editor.formatOnSave\": true" "$VSCODE_USER_DIR/settings.json"'
check "VS Code Cmd+T opens a pinned terminal editor" 'grep -q createTerminalEditor "$VSCODE_USER_DIR/keybindings.json" && grep -q pinEditor "$VSCODE_USER_DIR/keybindings.json"'
check "Cursor gets the same layout keys" 'grep -q "\"editor.minimap.enabled\": false" "$CURSOR_USER_DIR/settings.json" && grep -q createTerminalEditor "$CURSOR_USER_DIR/keybindings.json"'
check "VS Code keeps Explorer on the left" 'grep -q "\"workbench.sideBar.location\": \"left\"" "$VSCODE_USER_DIR/settings.json"'
check "VS Code opens Claude Code in the sidebar" 'grep -q "\"claudeCode.preferredLocation\": \"sidebar\"" "$VSCODE_USER_DIR/settings.json"'
check "the repo baseline opens Claude Code in the sidebar" 'grep -q "\"claudeCode.preferredLocation\": \"sidebar\"" "$REPO/skel/cursor/settings.json"'
check "VS Code defaults the right pane to Claude" 'grep -q "\"claudeCode.preferredLocation\": \"sidebar\"" "$VSCODE_USER_DIR/settings.json" && grep -q "\"chat.disableAIFeatures\": true" "$VSCODE_USER_DIR/settings.json"'
check "VS Code AI shortcut opens Claude" 'grep -q claude-vscode.sidebar.open "$VSCODE_USER_DIR/keybindings.json" && grep -q "$AI_SHORTCUT_KEY" "$VSCODE_USER_DIR/keybindings.json"'
check "Cursor keybindings are not given the VS Code AI shortcut" '! grep -q claude-vscode.sidebar.open "$CURSOR_USER_DIR/keybindings.json"'

echo "VS Code AI plugin choices"
vscode_apply_ai_plugin copilot >/dev/null
check "copilot keeps Copilot Chat on" 'grep -q "\"chat.disableAIFeatures\": false" "$VSCODE_USER_DIR/settings.json"'
check "copilot binds Cmd+Ctrl+I to Chat" 'grep -q workbench.action.chat.open "$VSCODE_USER_DIR/keybindings.json" && ! grep -q claude-vscode.sidebar.open "$VSCODE_USER_DIR/keybindings.json"'
vscode_apply_ai_plugin chatgpt >/dev/null
check "chatGPT hides Copilot Chat" 'grep -q "\"chat.disableAIFeatures\": true" "$VSCODE_USER_DIR/settings.json"'
check "chatGPT opens Codex on startup" 'grep -q "\"chatgpt.openOnStartup\": true" "$VSCODE_USER_DIR/settings.json"'
check "chatGPT binds Cmd+Ctrl+I to Codex" 'grep -q chatgpt.openSidebar "$VSCODE_USER_DIR/keybindings.json" && ! grep -q claude-vscode.sidebar.open "$VSCODE_USER_DIR/keybindings.json"'
vscode_apply_ai_plugin claude >/dev/null

vscode_after="$(cat "$VSCODE_USER_DIR/settings.json")"
cursor_after="$(cat "$CURSOR_USER_DIR/settings.json")"
vscode_keys="$(cat "$VSCODE_USER_DIR/keybindings.json")"
cursor_keys="$(cat "$CURSOR_USER_DIR/keybindings.json")"
out="$(bash "$REPO/setup-env.sh" -y --only cursor </dev/null 2>&1)"; rc=$?
check "a re-run exits 0" '[ "$rc" -eq 0 ]'
check "a re-run leaves VS Code settings unchanged" '[ "$(cat "$VSCODE_USER_DIR/settings.json")" = "$vscode_after" ]'
check "a re-run leaves Cursor settings unchanged" '[ "$(cat "$CURSOR_USER_DIR/settings.json")" = "$cursor_after" ]'
check "a re-run leaves VS Code keybindings unchanged" '[ "$(cat "$VSCODE_USER_DIR/keybindings.json")" = "$vscode_keys" ]'
check "a re-run leaves Cursor keybindings unchanged" '[ "$(cat "$CURSOR_USER_DIR/keybindings.json")" = "$cursor_keys" ]'

echo
echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
