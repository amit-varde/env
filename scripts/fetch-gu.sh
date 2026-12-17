#!/usr/bin/env bash
# =============================================================================
# File:        scripts/fetch-gu.sh
# =============================================================================
#
# DESCRIPTION: Check out amit-varde/good-utils at the pinned tag and print its
#   bin/ folder. For a machine that must not install anything, CI above all:
#   point GU_BIN_DIR at the printed folder and env's hook, scripts and tests use
#   the scanners in it. On your own machine install the package instead:
#   env-install gu.
#
# USAGE:
#   scripts/fetch-gu.sh DIR
#   GU_BIN_DIR="$(scripts/fetch-gu.sh "$RUNNER_TEMP/good-utils")"
#
# SETTINGS: gu.repo_url and gu.ci_ref in config/tools.yaml
#
# EXIT CODES:
#   0 - DIR holds that tag; its bin/ folder is on stdout
#   1 - the settings cannot be read, the clone failed, or DIR holds something else
#   2 - bad usage
#
# STATE: DIR. Nothing else is written, and nothing already there is removed.
# FAILURE AND RECOVERY: the clone goes to DIR.partial-<pid> and is renamed when
#   it is complete, so a killed run leaves no half checkout at DIR. Run it
#   again; a leftover DIR.partial-* can be deleted.
# =============================================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/common.bash
source "$ROOT/lib/common.bash"
# shellcheck source=../lib/gu.bash
source "$ROOT/lib/gu.bash"

[ $# -eq 1 ] && [ -n "$1" ] || { echo "usage: scripts/fetch-gu.sh DIR" >&2; exit 2; }
dir="$1"
url="$(gu_conf repo_url)" || die "config/tools.yaml has no gu.repo_url"
ref="$(gu_conf ci_ref)" || die "config/tools.yaml has no gu.ci_ref"

# at_ref: exit 0 when DIR is a checkout whose HEAD is the pinned tag.
at_ref() {
  local head tag
  [ -d "$dir/.git" ] || return 1
  head="$(git -C "$dir" rev-parse HEAD 2>/dev/null)" || return 1
  tag="$(git -C "$dir" rev-parse --verify --quiet "$ref^{commit}")" || return 1
  [ "$head" = "$tag" ]
}

if ! at_ref; then
  [ -e "$dir" ] && die "$dir is there and is not a checkout of $ref. Move it, or name another folder."
  part="$dir.partial-$$"
  GIT_TERMINAL_PROMPT=0 git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ref" "$url" "$part" >&2 \
    || die "could not clone $url at $ref"
  mv "$part" "$dir" || die "could not rename $part to $dir"
  at_ref || die "$dir was cloned but its HEAD is not $ref"
fi
printf '%s\n' "$(cd "$dir" && pwd)/bin"
