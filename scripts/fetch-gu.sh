#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/scripts/fetch-gu.sh
# Description: Put the released gu package of config/gu.yaml where CI can run it
# -----------------------------------------------------------------------------
# CI has no Homebrew install of gu, and env's secret gate, identity gate and
# release tests run the published tools. This clones good-utils at ci.ref of
# config/gu.yaml and, under GitHub Actions, tells the later steps about it: GU_PKG_DIR
# (read by lib/gu-pkg.bash) and the two bin folders on PATH.
#
# Usage: scripts/fetch-gu.sh DIR     # DIR must not exist yet
#        Then, outside GitHub Actions: export GU_PKG_DIR=DIR
# Exit:  0 cloned, 1 not cloned (nothing is left behind), 2 bad usage
# Recovery: a network failure is safe to re-run; DIR is removed on failure.
# -----------------------------------------------------------------------------
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

[ $# -eq 1 ] || { echo "usage: scripts/fetch-gu.sh DIR" >&2; exit 2; }
dir="$1"
[ ! -e "$dir" ] || { echo "fetch-gu: $dir already exists" >&2; exit 2; }

# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/gu-pkg.bash
source "$REPO/lib/gu-pkg.bash"

url="$(gu_pkg_conf ci.repo_url)"
ref="$(gu_pkg_conf ci.ref)"
[ -n "$url" ] && [ -n "$ref" ] || die "fetch-gu: config/gu.yaml needs ci.repo_url and ci.ref"

GIT_TERMINAL_PROMPT=0 git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ref" "$url" "$dir" \
    || { rm -rf "$dir"; die "fetch-gu: could not clone $url at $ref"; }
dir="$(cd "$dir" && pwd)"
[ -x "$dir/bin/env-scan" ] && [ -x "$dir/plugins/gu/bin/gu" ] \
    || { rm -rf "$dir"; die "fetch-gu: $url at $ref has no bin/env-scan or plugins/gu/bin/gu"; }

if [ -n "${GITHUB_ENV:-}" ]; then
    echo "GU_PKG_DIR=$dir" >> "$GITHUB_ENV"
    printf '%s\n' "$dir/bin" "$dir/plugins/gu/bin" >> "$GITHUB_PATH"
fi
echo "gu $ref at $dir"
