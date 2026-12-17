#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-install-gu.sh
# Description: tools/install_gu.sh installs gu and its Claude Code plugin,
#              leaves what is there alone, and finishes a half-done install.
# -----------------------------------------------------------------------------
# brew, claude and curl are fakes on PATH. Each keeps what it has "installed"
# as files under the temp folder and logs every call, so nothing is installed or
# downloaded. A real brew or claude on the machine is never run: the fakes come
# first on PATH, and the "no claude" case runs with a PATH that holds neither.
#
# It also checks that the two places that name the plugin agree:
# skel/claude/settings.json and config/gu.yaml.
#
# Usage: tests/test-install-gu.sh
# Needs: python3 (to read settings.json)
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$REPO/tools/install_gu.sh"
export BU="$REPO"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/install-gu-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
mkdir -p "$HOME" "$T/bin" "$T/claude-bin" "$T/state"
unset GU_PKG_DIR

# brew: list, install, upgrade, reinstall. State: state/formula.
cat > "$T/bin/brew" <<EOS
#!/bin/sh
echo "\$*" >> "$T/brew.log"
case "\$1" in
  --prefix)          echo "$T/prefix" ;;
  list)              [ -f "$T/state/formula" ] ;;
  install|reinstall) : > "$T/state/formula" ;;
  upgrade)           exit 0 ;;
esac
EOS
# claude: plugin marketplace add|list|update, plugin install|list|update|uninstall.
# state/fail-plugin makes "plugin install" fail, as a dropped network would.
cat > "$T/claude-bin/claude" <<EOS
#!/bin/sh
echo "\$*" >> "$T/claude.log"
case "\$*" in
  "plugin marketplace list")   [ -f "$T/state/marketplace" ] && printf '  > gu\n    Source: Git\n'; exit 0 ;;
  "plugin marketplace add "*)  : > "$T/state/marketplace" ;;
  "plugin list")               [ -f "$T/state/plugin" ] && echo "  > gu@gu"; exit 0 ;;
  "plugin install "*)          [ -f "$T/state/fail-plugin" ] && exit 1; : > "$T/state/plugin" ;;
  "plugin uninstall "*)        rm -f "$T/state/plugin" ;;
esac
exit 0
EOS
# curl: "downloads" an installer that records the arguments it is run with.
cat > "$T/bin/curl" <<EOS
#!/bin/sh
echo "\$*" >> "$T/curl.log"
out=""
while [ \$# -gt 0 ]; do [ "\$1" = -o ] && out="\$2"; shift; done
[ -f "$T/state/fail-curl" ] && exit 22
printf 'echo "installer \$*" >> "%s"\n' "$T/installer.log" > "\$out"
EOS
chmod +x "$T/bin/brew" "$T/bin/curl" "$T/claude-bin/claude"

pass=0; fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else
    echo "  FAIL $1"; fail=$((fail + 1))
    printf '%s\n' "rc=${rc:-n/a}" "${out:-}" | tail -10 | sed 's/^/       | /'
  fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
logged() { grep -qxF -- "$2" "$T/$1.log" 2>/dev/null; }
changes() { grep -cE '^(install|upgrade|reinstall|plugin (install|update|uninstall)|plugin marketplace (add|update))' "$T/brew.log" "$T/claude.log" 2>/dev/null | awk -F: '{ n += $NF } END { print n + 0 }'; }
reset() { rm -f "$T"/*.log "$T"/state/*; }
forget_logs() { rm -f "$T"/*.log; }
# run ARGS...: the installer with every fake; run_no_claude without claude.
run() { out="$(PATH="$T/bin:$T/claude-bin:/usr/bin:/bin" bash "$S" "$@" 2>&1)"; rc=$?; }
run_no_claude() { out="$(PATH="$T/bin:/usr/bin:/bin" bash "$S" "$@" 2>&1)"; rc=$?; }

echo "a fresh machine"
reset; run
check "it exits 0"                         '[ "$rc" -eq 0 ]'
check "the formula is installed by its full name" 'logged brew "install amit-varde/tap/gu"'
check "the marketplace is added"           'logged claude "plugin marketplace add amit-varde/good-utils"'
check "the plugin is installed"            'logged claude "plugin install gu@gu"'

echo "run again"
forget_logs; run
check "it exits 0 and changes nothing"     '[ "$rc" -eq 0 ] && [ "$(changes)" -eq 0 ]'

echo "update"
forget_logs; run --update
check "the formula is upgraded"            'logged brew "upgrade amit-varde/tap/gu"'
check "the marketplace is refreshed"       'logged claude "plugin marketplace update gu"'
check "the plugin is updated"              'logged claude "plugin update gu@gu"'

echo "reinstall"
forget_logs; run --reinstall
check "the formula is reinstalled"         'logged brew "reinstall amit-varde/tap/gu"'
check "the plugin is removed and installed" 'logged claude "plugin uninstall gu@gu" && logged claude "plugin install gu@gu"'

echo "a half-done install"
reset; : > "$T/state/fail-plugin"; run
check "a failed plugin install is exit 1"  '[ "$rc" -eq 1 ]'
check "the formula is in all the same"     '[ -f "$T/state/formula" ]'
rm -f "$T/state/fail-plugin"; forget_logs; run
check "the next run finishes it"           '[ "$rc" -eq 0 ] && [ -f "$T/state/plugin" ]'
check "and installs only what was missing" '! logged brew "install amit-varde/tap/gu" && [ "$(changes)" -eq 1 ]'

echo "no claude"
reset; run_no_claude
check "it exits 0 and says it skipped the plugin" '[ "$rc" -eq 0 ] && contains "$out" "claude is not installed"'
check "the formula is still installed"     'logged brew "install amit-varde/tap/gu"'

echo "--dry-run"
reset; run --dry-run
check "it exits 0 and changes nothing"     '[ "$rc" -eq 0 ] && [ "$(changes)" -eq 0 ]'

echo "a copy from the installer stays with the installer"
reset; mkdir -p "$HOME/.local/share/gu"; : > "$HOME/.local/share/gu/installed.txt"
run --update
check "the installer is run, not brew"     '[ "$rc" -eq 0 ] && [ -f "$T/installer.log" ] && ! logged brew "install amit-varde/tap/gu"'
check "it is fetched over https only"      'grep -q -- "--proto =https --proto-redir =https" "$T/curl.log"'
forget_logs; run --reinstall
check "a reinstall uninstalls first"       '[ "$(sed -n 1p "$T/installer.log")" = "installer --uninstall" ] && [ "$(wc -l < "$T/installer.log" | tr -d " ")" = 2 ]'
forget_logs; : > "$T/state/fail-curl"; run --update
check "a failed download runs nothing"     '[ "$rc" -eq 1 ] && [ ! -f "$T/installer.log" ]'
rm -rf "$HOME/.local"

echo "detection: present means the package and the plugin"
# A package tree as Homebrew and the installer lay it out.
mkdir -p "$T/pkg/bin" "$T/pkg/plugins/gu/bin"
printf '#!/bin/sh\necho "gu 9.9.9"\n' > "$T/pkg/plugins/gu/bin/gu"
printf '#!/bin/sh\nexit 0\n' > "$T/pkg/bin/env-scan"
chmod +x "$T/pkg/plugins/gu/bin/gu" "$T/pkg/bin/env-scan"
# present PATH PKG_DIR -> exit status of tool_present gu; prints the version.
present() {
  PATH="$1" GU_PKG_DIR="$2" bash -c 'source "$BU/tools/lib.sh"; source "$BU/tools/detect.sh"
    tool_present gu || exit 1; tool_version gu'
}
reset
check "package without the plugin is not present" '! present "$T/claude-bin:/usr/bin:/bin" "$T/pkg" >/dev/null'
: > "$T/state/plugin"
check "with the plugin it is, at its version" '[ "$(present "$T/claude-bin:/usr/bin:/bin" "$T/pkg")" = 9.9.9 ]'
check "a plugin without the package is not present" '! present "$T/claude-bin:/usr/bin:/bin" "$T/no-such" >/dev/null'
check "without claude the package is enough" 'present "/usr/bin:/bin" "$T/pkg" >/dev/null'
# A lone env-scan, such as one left by an old env checkout on PATH.
mkdir -p "$T/old/bin"; cp "$T/pkg/bin/env-scan" "$T/old/bin/"
check "a lone env-scan is not the package" '! present "/usr/bin:/bin" "$T/old" >/dev/null'

echo "setup-env.sh's gu step runs the same installer"
step_gu() { out="$(PATH="$T/bin:$T/claude-bin:/usr/bin:/bin" GU_PKG_DIR="$T/no-such" bash -c '
  source "$BU/lib/common.bash"; source "$BU/lib/gu-pkg.bash"; confirm() { return 0; }; gu_pkg_install' 2>&1)"; rc=$?; }
reset; SETUP_ENV_LOG="$T/setup-env.log" step_gu
check "it installs the formula and the plugin" 'logged brew "install amit-varde/tap/gu" && logged claude "plugin install gu@gu"'
reset; : > "$T/state/plugin"; forget_logs
out="$(PATH="$T/claude-bin:/usr/bin:/bin" GU_PKG_DIR="$T/pkg" bash -c 'source "$BU/lib/common.bash"; source "$BU/lib/gu-pkg.bash"; gu_pkg_install' 2>&1)"
check "with both there it installs nothing" 'contains "$out" "are installed" && [ "$(changes)" -eq 0 ]'
mkdir -p "$T/pkg/lib"; echo x > "$T/pkg/lib/x.bash"
printf '#!/bin/sh\n[ "$1" = --prefix ] && { echo "%s"; exit 0; }\necho "gu 9.9.9"\n' "$T/pkg/plugins/gu" > "$T/pkg/plugins/gu/bin/gu"
out="$(GU_PKG_DIR="$T/pkg" bash -c 'source "$BU/lib/common.bash"; source "$BU/lib/gu-pkg.bash"; gu_pkg_path lib/x.bash' 2>&1)"
check "a file inside the package is found through gu --prefix" '[ -f "$out" ] && contains "$out" "/pkg/lib/x.bash"'

echo "the settings agree"
# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/gu-pkg.bash
source "$REPO/lib/gu-pkg.bash"
# shellcheck source=tools/lib.sh
source "$REPO/tools/lib.sh"
setting_json() { python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2:]: d = d[k]
print(str(d).lower() if isinstance(d, bool) else d)' "$REPO/skel/claude/settings.json" "$@"; }
id="$(gu_pkg_conf package.plugin)"; name="${id#*@}"
check "settings.json has the marketplace of config/gu.yaml" \
      '[ "$(setting_json extraKnownMarketplaces "$name" source repo)" = "$(gu_pkg_conf package.marketplace)" ]'
check "settings.json enables the plugin of config/gu.yaml" '[ "$(setting_json enabledPlugins "$id")" = true ]'
check "CI is pinned to a release tag"      'case "$(gu_pkg_conf ci.ref)" in v[0-9]*.[0-9]*.[0-9]*) true ;; *) false ;; esac'
check "gu is installed after claude"       'printf "%s\n" "${INSTALL_ORDER[@]}" | awk "\$0 == \"claude\" { c = 1 } \$0 == \"gu\" { exit !c } END { if (!c) exit 1 }"'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
