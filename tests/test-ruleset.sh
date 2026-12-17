#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-ruleset.sh
# Description: config/branchset_rules.yaml protects the trunk, and names checks
#              that CI really reports.
# -----------------------------------------------------------------------------
# env keeps its own ruleset file; the tool that applies it, gh_ruleset.sh,
# comes with the installed gu package. That tool has its own tests in
# good-utils. What is checked here is this repo's policy, read from the payload
# the tool would send, so a key it does not send cannot look like protection.
#
# A required status check matches a CHECK RUN, which is named after a JOB and
# not after the workflow. A name no job produces leaves every pull request
# blocked for good, so the list is compared with the jobs in ci.yml.
#
# Nothing is sent anywhere: --show contacts nobody.
#
# Usage: tests/test-ruleset.sh
# Needs: python3, and gu installed (or GU_PKG_DIR naming a good-utils checkout)
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"
# shellcheck source=lib/common.bash
source "$REPO/lib/common.bash"
# shellcheck source=lib/gu-pkg.bash
source "$REPO/lib/gu-pkg.bash"

SH="$(gu_pkg_path tools/gh_ruleset.sh)" \
  || { echo "gu is not installed. Fix: env-install gu, or set GU_PKG_DIR (scripts/fetch-gu.sh)" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "python3 is required" >&2; exit 1; }

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}

F="$REPO/config/branchset_rules.yaml"
# show NAME [FILE] -> the JSON payload for one ruleset.
show() { "$SH" --conf "${2:-$F}" --show "$1"; }
# ask JSON PYTHON_EXPRESSION -> the expression's value, over d (the payload)
# and r (its rules by type).
ask() {
  printf '%s' "$1" | python3 -c 'import json, sys
d = json.load(sys.stdin)
r = {x["type"]: x.get("parameters", {}) for x in d["rules"]}
v = eval(sys.argv[1])
print(str(v).lower() if isinstance(v, bool) else v)' "$2"
}
# The job names of ci.yml, with the test matrix expanded.
ci_jobs() {
  python3 - "$REPO/.github/workflows/ci.yml" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
names = re.findall(r'^    name: (.+)$', src, re.M)
m = re.search(r'^        os: \[(.+)\]$', src, re.M)
oses = [o.strip() for o in m.group(1).split(',')] if m else []
out = []
for n in names:
    if '${{ matrix.os }}' in n:
        out += [n.replace('${{ matrix.os }}', o) for o in oses]
    else:
        out.append(n)
print(','.join(sorted(out)))
PY
}

echo "the default branch"
B="$(show default_branch)" || B='{}'
check "it covers the default branch"  '[ "$(ask "$B" "d[\"conditions\"][\"ref_name\"][\"include\"][0]")" = "~DEFAULT_BRANCH" ]'
check "it is enforced"                '[ "$(ask "$B" "d[\"enforcement\"]")" = active ]'
check "no deletion, no force push"    '[ "$(ask "$B" "\"deletion\" in r and \"non_fast_forward\" in r")" = true ]'
# The pull request rule must stay ON. The approval count is 0 on purpose: one
# maintainer cannot approve their own pull request.
check "changes go through a pull request" '[ "$(ask "$B" "\"pull_request\" in r")" = true ]'
check "no approvals are required, on purpose" \
      '[ "$(ask "$B" "r[\"pull_request\"][\"required_approving_review_count\"]")" = 0 ]'
check "every required status check is a real ci.yml job" \
      '[ "$(ask "$B" "\",\".join(sorted(c[\"context\"] for c in r[\"required_status_checks\"][\"required_status_checks\"]))")" = "$(ci_jobs)" ]'
check "and counts only when GitHub Actions reports it" \
      '[ "$(ask "$B" "all(c.get(\"integration_id\") == 15368 for c in r[\"required_status_checks\"][\"required_status_checks\"])")" = true ]'
check "no bypass actor"               '[ "$(ask "$B" "len(d[\"bypass_actors\"])")" = 0 ]'

echo "release tags"
R="$(show release_tags)" || R='{}'
check "a tag cannot be moved or deleted" \
      '[ "$(ask "$R" "d[\"target\"] == \"tag\" and \"update\" in r and \"deletion\" in r")" = true ]'
check "no bypass actor"               '[ "$(ask "$R" "len(d[\"bypass_actors\"])")" = 0 ]'

echo "every ruleset in the file"
names="$(yaml_subset_parse "$F" 1 | awk -F'\t' '{ split($1, k, "."); print k[1] }' | sort -u)"
check "there is at least one"        '[ -n "$names" ]'
for name in $names; do
  P="$(show "$name")" || P='{}'
  check "$name: the tool accepts it, and nothing may bypass it" '[ "$(ask "$P" "len(d[\"bypass_actors\"])")" = 0 ]'
  # Push rulesets are organization-only: shipped active here, one would make
  # every --enable-all end in a refusal.
  check "$name: is not a push ruleset" '[ "$(ask "$P" "d[\"target\"]")" != push ]'
done

# naming_conventions ships COMMENTED OUT: GitHub refuses metadata rules on this
# repo (they need an organization or a paid plan). Stripping the comment prefix
# proves the block is still real config, and the patterns are pinned here by the
# names they must accept and refuse: one that fights the tooling gets switched
# off.
echo "the commented naming rules"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/ruleset-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
nc="$T/naming-conventions.yaml"
sed -n '/^# naming_conventions:/,/^#   bypass_actors:/p' "$F" | sed 's/^# \{0,1\}//' > "$nc"
check "it is still valid config"      'show naming_conventions "$nc" >/dev/null 2>&1'
pattern() { yaml_subset_parse "$nc" 1 | awk -F'\t' -v k="naming_conventions.$1" '$1 == k { print $2 }'; }
bp="$(pattern branch_name_pattern)"
cp_="$(pattern commit_message_pattern)"
accepts()  { printf '%s' "$2" | grep -qE "$1"; }
check "the branch pattern is set"        '[ -n "$bp" ]'
check "it accepts a Claude Code branch"  'accepts "$bp" claude/blissful-ishizaka-d08e9f'
check "it accepts a Cursor branch"       'accepts "$bp" cursor/some-change'
check "it accepts a fork-sync branch"    'accepts "$bp" send/upstream-fix'
check "it accepts a conventional branch" 'accepts "$bp" feat/add-a-thing'
check "it rejects a bare branch name"    '! accepts "$bp" worktree-ci-gate-waits'
check "it rejects a trailing slash"      '! accepts "$bp" claude/'
check "the commit pattern is set"        '[ -n "$cp_" ]'
check "it accepts a conventional subject" 'accepts "$cp_" "feat: add a thing"'
check "it accepts a scoped subject"      'accepts "$cp_" "fix(parser): handle lists"'
# Without this arm the rule flags every merge GitHub itself creates.
check "it accepts a PR merge commit"     'accepts "$cp_" "Merge pull request #18 from owner/claude/x"'
check "it accepts a branch merge commit" 'accepts "$cp_" "Merge remote-tracking branch origin/main into x"'
check "it rejects a bare wip subject"    '! accepts "$cp_" wip'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
