# shellcheck shell=bash
# Shared helpers for scripts/ (sourced).
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The repo these scripts act on. blocklist_file / blocklist_pattern default to
# it, so a stray $BU from the user's login shell cannot redirect them.
SCAN_ROOT="$ROOT"

# load_scan_patterns: the secret/PII patterns and the blocklist readers. They are
# defined once, in the installed gu package, and its env-scan reads the same
# file, so the export scrubbers and the scan can never drift apart. Exits 1 when
# the package is missing: a scrubber with no patterns would pass everything.
# Sets BLOCKLIST to the live blocklist file, or empty when there is none.
load_scan_patterns() {
  local file
  # shellcheck source=../lib/common.bash
  . "$ROOT/lib/common.bash"
  # shellcheck source=../lib/gu.bash
  . "$ROOT/lib/gu.bash"
  file="$(gu_lib scan-patterns.bash)" \
    || die "gu is not installed, so there are no scan patterns to scrub with. Fix: env-install gu"
  # shellcheck disable=SC1090  # the path is the installed package's
  . "$file"
  # shellcheck disable=SC2034  # read by the scripts that source this
  BLOCKLIST="$(blocklist_file "$ROOT")"
}
