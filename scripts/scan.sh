#!/usr/bin/env bash
# Scan what git would commit for secrets, absolute home paths and blocklisted
# terms. Exit 1 on any finding. Use before every commit:  ./scripts/scan.sh
#
# This is a shim. The scanner is env-scan from the published gu package
# (gu.yaml), the same one the pre-commit hook and CI run.
#
# Options are passed straight through; see `env-scan --help`:
#   --staged         only what is staged (what the pre-commit hook uses)
#   --skip CATEGORY  / --only CATEGORY   (secret assign abs-path email blocklist)
#   -q, --quiet
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$ROOT"
# shellcheck source=lib/common.bash
source "$ROOT/lib/common.bash"
# shellcheck source=lib/gu-pkg.bash
source "$ROOT/lib/gu-pkg.bash"
scan="$(gu_pkg_need env-scan)" || exit 2
exec "$scan" --repo "$ROOT" "$@"
