#!/usr/bin/env bash
# Independent live driver for the merge half of the no-mistakes PR body
# attestation head guard under review.
#
# The product under test is the real bin/fm-pr-merge.sh CLI: its preflight reads
# the live pull request state and then runs the forge merge. The only emulated
# piece is the forge CLI itself (a case-local fake `gh` serving synthetic GitHub
# JSON and recording the merge call), the local-emulator shape a forge can be
# stood in for with. Expectations come from the stated intent:
#   - a body stamped for another head is refused at merge in EVERY home, with no
#     switch, no override and no golden-checks escape hatch;
#   - a body carrying no attestation at all is refused only in a home that set
#     config/pr-attestation-guard, and otherwise merges exactly as before;
#   - a pr=manual lane is exempt, because its pipeline writes no body;
#   - a behind branch is not updated through the forge when the body attests the
#     live head, because the update would move the head off its stamp.
set -u

REPO=${1:?usage: merge-driver.sh <repo-root> <work-dir>}
WORK=${2:?usage: merge-driver.sh <repo-root> <work-dir>}
mkdir -p "$WORK"

HELPERS=$REPO/tests/.live-driver-helpers.$$.sh
awk '!/^test_[A-Za-z0-9_]+$/' "$REPO/tests/fm-pr-merge.test.sh" > "$HELPERS"

# shellcheck source=/dev/null
. "$HELPERS"
cleanup() { rm -f "$HELPERS"; }
trap cleanup EXIT INT TERM

failures=0
ok() { printf 'PASS %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; failures=$((failures + 1)); }

LIVE=1111111111111111111111111111111111111111
STALE=2222222222222222222222222222222222222222
URL=https://github.com/example/repo/pull/77

# Run the real merge CLI for one case; prints nothing, leaves rc in $?.
merge() {  # <case-dir> [args...]
  local case_dir=$1 rc
  shift
  set +e
  run_pr_merge "$case_dir" task-x1 "$URL" "$@" > "$case_dir/stdout" 2> "$case_dir/stderr"
  rc=$?
  set -e
  return "$rc"
}

echo "== M1: a body stamped for an earlier head refuses the merge in an unopted home =="
case_dir=$(make_case m1-stale-unopted)
add_gh_mocks "$case_dir" "$LIVE"
printf '%s\n' "<!-- no-mistakes-pipeline-attestation:v1 {\"head_sha\":\"$STALE\",\"steps\":[]} -->" \
  > "$case_dir/github-body"
: > "$case_dir/gh.log"
if merge "$case_dir"; then no "M1: a stale stamp was merged (checks were green)"; else ok "M1: merge refused"; fi
grep -Fq 'does not attest' "$case_dir/stderr" && ok "M1: refusal names the mismatch" \
  || no "M1: refusal text missing: $(cat "$case_dir/stderr")"
grep -Fq "$STALE" "$case_dir/stderr" && ok "M1: refusal names the attested commit" \
  || no "M1: refusal did not name the attested commit"
grep -Fq "$LIVE" "$case_dir/stderr" && ok "M1: refusal names the live head" \
  || no "M1: refusal did not name the live head"
if grep -q '^pr merge' "$case_dir/gh.log"; then no "M1: the forge merge still ran"; else ok "M1: no forge merge command"; fi

echo "== M2: the same body with NO attestation merges in an unopted home (backward compat) =="
case_dir=$(make_case m2-absent-unopted)
add_gh_mocks "$case_dir" "$LIVE"
printf '%s\n' 'A pull request body with no pipeline attestation.' > "$case_dir/github-body"
: > "$case_dir/gh.log"
if merge "$case_dir"; then ok "M2: merge proceeded"; else no "M2: an unopted home lost its merge: $(cat "$case_dir/stderr")"; fi
grep -q '^pr merge' "$case_dir/gh.log" && ok "M2: forge merge ran" || no "M2: no forge merge command"
grep -q "match-head-commit $LIVE" "$case_dir/gh.log" && ok "M2: merge bound the live head" \
  || no "M2: merge did not bind the live head: $(cat "$case_dir/gh.log")"

echo "== M3: that unbound body refuses once the home opts in =="
case_dir=$(make_case m3-absent-opted)
add_gh_mocks "$case_dir" "$LIVE"
: > "$case_dir/home/config/pr-attestation-guard"
printf '%s\n' 'A pull request body with no pipeline attestation.' > "$case_dir/github-body"
: > "$case_dir/gh.log"
if merge "$case_dir"; then no "M3: an opted-in home merged an unbound head"; else ok "M3: merge refused"; fi
# The refusal may come from the merge preflight itself or from the registration
# re-record it runs first; either way it must say the head could not be bound.
if grep -Fq 'cannot bind the head' "$case_dir/stderr" || grep -Fq 'does not bind head' "$case_dir/stderr"; then
  ok "M3: refusal reports the unbound head"
else
  no "M3: refusal text missing: $(cat "$case_dir/stderr")"
fi
if grep -q '^pr merge' "$case_dir/gh.log"; then no "M3: the forge merge still ran"; else ok "M3: no forge merge command"; fi

echo "== M4: a pr=manual lane is exempt even in an opted-in home with no attestation =="
case_dir=$(make_case m4-manual-exempt)
add_gh_mocks "$case_dir" "$LIVE"
: > "$case_dir/home/config/pr-attestation-guard"
printf '%s\n' 'A worker-written pull request body with no pipeline attestation.' > "$case_dir/github-body"
set_pr_text "$case_dir" manual
grep -qxF 'pr_text=manual' "$case_dir/state/task-x1.meta" || no "M4: fixture did not record pr_text=manual"
: > "$case_dir/gh.log"
if merge "$case_dir"; then ok "M4: the manual lane merged"; else no "M4: the exemption failed: $(cat "$case_dir/stderr")"; fi
grep -q '^pr merge' "$case_dir/gh.log" && ok "M4: forge merge ran" || no "M4: no forge merge command"

echo "== M5: a behind lane whose body attests its live head refuses the branch update =="
case_dir=$(make_case m5-behind-stamped)
add_gh_mocks "$case_dir" "$LIVE"
jq '.mergeStateStatus = "BEHIND"' "$case_dir/github-view.json" > "$case_dir/view.tmp"
mv "$case_dir/view.tmp" "$case_dir/github-view.json"
: > "$case_dir/gh.log"
if merge "$case_dir" --update-branch; then no "M5: the forge-side branch update was allowed"; else ok "M5: branch update refused"; fi
grep -Fq 'refusing to update the source branch' "$case_dir/stderr" && ok "M5: refusal explains why" \
  || no "M5: refusal text missing: $(cat "$case_dir/stderr")"
if grep -q '/update-branch' "$case_dir/gh.log"; then no "M5: the refused update still reached the forge"; else ok "M5: the branch was never touched"; fi

echo "== M6 (adversarial): --attended-override does not buy a stale stamp a merge =="
case_dir=$(make_case m6-attended-stale)
add_gh_mocks "$case_dir" "$LIVE"
printf '%s\n' "<!-- no-mistakes-pipeline-attestation:v1 {\"head_sha\":\"$STALE\",\"steps\":[]} -->" \
  > "$case_dir/github-body"
: > "$case_dir/gh.log"
if merge "$case_dir" --attended-override; then no "M6: --attended-override merged a stale stamp"; else ok "M6: still refused"; fi
if grep -q '^pr merge' "$case_dir/gh.log"; then no "M6: the forge merge still ran"; else ok "M6: no forge merge command"; fi

echo "merge-driver: failures=$failures"
[ "$failures" -eq 0 ]
