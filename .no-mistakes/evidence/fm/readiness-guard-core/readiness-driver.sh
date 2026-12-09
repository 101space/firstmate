#!/usr/bin/env bash
# Independent live driver for the readiness half of the no-mistakes PR
# body-attestation head guard under review.
#
# The product under test is the real bin/fm-pr-check.sh CLI. Only the forge CLI
# it shells out to is emulated: the case-local fake `gh` serves synthetic
# GitHub JSON (a live head plus a live body), exactly the local-emulator shape
# a forge can be stood in for with. Every expectation below is derived from the
# stated intent, not from the implementation:
#   - a body stamped for a head other than the live head refuses readiness in
#     EVERY home, with no switch and no override;
#   - a body carrying no attestation at all refuses readiness only in a home
#     that opted in with config/pr-attestation-guard, and otherwise registers
#     exactly as before the guard existed;
#   - a body whose attestation names the live head registers ready.
set -u

REPO=${1:?usage: readiness-driver.sh <repo-root> <work-dir>}
WORK=${2:?usage: readiness-driver.sh <repo-root> <work-dir>}
mkdir -p "$WORK"

# The suite's own honest fakes (fake gh, fake home layout) with its bare
# test-invocation lines stripped, so this driver borrows the emulator only and
# asserts the intent itself. The stripped copy lives under tests/ for the run
# so tests/lib.sh resolves the repository root correctly, and is removed on exit.
HELPERS=$REPO/tests/.live-driver-helpers.$$.sh
awk '!/^test_[A-Za-z0-9_]+$/' "$REPO/tests/fm-pr-check-security.test.sh" > "$HELPERS"

# shellcheck source=/dev/null
. "$HELPERS"
# Armed after the helper library, which installs its own EXIT trap for its
# temp root; mine must be the one that survives.
cleanup() { rm -f "$HELPERS"; }
trap cleanup EXIT INT TERM

# The security suite's restricted PATH deliberately excludes the NixOS coreutils
# dir this host keeps uname in, which bin/fm-pr-lib.sh calls. Add only that one
# directory rather than the host PATH, so the fake gh and fake git stay first.
BASE_PATH="$(dirname "$(command -v uname)"):$BASE_PATH"

failures=0
ok() { printf 'PASS %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; failures=$((failures + 1)); }

HEAD=${LIVE_HEAD:-0123456789abcdef0123456789abcdef01234567}
STALE=fedcba9876543210fedcba9876543210fedcba98
URL=https://github.com/o/r/pull/4

stamped() { printf '<!-- no-mistakes-pipeline-attestation:v1 {"head_sha":"%s","steps":[]} -->\n' "$1"; }

# Run the real registration CLI for one case and print "<rc>|<stderr>|...".
register() {  # <dir> [env assignments...]
  local dir=$1 rc
  shift
  set +e
  ( export "$@"; run_check_entry "$dir" task-a "$URL" ) > "$dir/stdout" 2> "$dir/stderr"
  rc=$?
  set -e
  printf '%s\n' "$rc"
}

no_pr_recorded() {  # <dir>
  ! grep -q '^pr=' "$1/home/state/task-a.meta" && [ ! -e "$1/home/state/task-a.check.sh" ]
}

echo "== S1: a body stamped for an earlier head refuses readiness in an unopted home =="
dir=$(make_case s1-stale-unopted)
write_task_meta "$dir"
rc=$(register "$dir" FM_TEST_GH_HEAD="$HEAD" FM_TEST_GH_BODY="$(stamped "$STALE")")
[ "$rc" -ne 0 ] && ok "S1: registration refused (rc=$rc)" || no "S1: registration was accepted with a stale stamp (rc=$rc)"
grep -Fq "does not attest the head it holds" "$dir/stderr" \
  && ok "S1: refusal names the stale stamp" || no "S1: refusal did not name the stale stamp: $(cat "$dir/stderr")"
no_pr_recorded "$dir" && ok "S1: no pr= recorded and no poll armed" || no "S1: a refused lane still recorded/armed"

echo "== S2: no attestation at all registers as before in an unopted home =="
dir=$(make_case s2-absent-unopted)
write_task_meta "$dir"
rc=$(register "$dir" FM_TEST_GH_HEAD="$HEAD" FM_TEST_GH_BODY='A pull request body with no pipeline attestation.')
[ "$rc" -eq 0 ] && ok "S2: registration proceeded (rc=0)" || no "S2: an unopted home lost readiness (rc=$rc): $(cat "$dir/stderr")"
grep -qxF "pr=$URL" "$dir/home/state/task-a.meta" && ok "S2: pr= recorded" || no "S2: pr= not recorded"
[ -f "$dir/home/state/task-a.check.sh" ] && ok "S2: merge poll armed" || no "S2: merge poll not armed"

echo "== S3: the same unopted-in body refuses once the home opts in =="
dir=$(make_case s3-absent-opted)
write_task_meta "$dir"
: > "$dir/home/config/pr-attestation-guard"
rc=$(register "$dir" FM_TEST_GH_HEAD="$HEAD" FM_TEST_GH_BODY='A pull request body with no pipeline attestation.')
[ "$rc" -ne 0 ] && ok "S3: opted-in home refused (rc=$rc)" || no "S3: opted-in home registered an unbound head (rc=$rc)"
grep -Fq "does not bind head $HEAD" "$dir/stderr" \
  && ok "S3: refusal reports an unbound readiness" || no "S3: refusal text missing: $(cat "$dir/stderr")"
no_pr_recorded "$dir" && ok "S3: no pr= recorded and no poll armed" || no "S3: an unbound lane still recorded/armed"

echo "== S4 (adversarial): prose quoting the live head does not rescue a stale stamp =="
dir=$(make_case s4-prose-decoy)
write_task_meta "$dir"
decoy=$(printf 'The pipeline validated %s before the merge.\n\n%s\n' "$HEAD" "$(stamped "$STALE")")
rc=$(register "$dir" FM_TEST_GH_HEAD="$HEAD" FM_TEST_GH_BODY="$decoy")
[ "$rc" -ne 0 ] && ok "S4: refused despite the decoy prose (rc=$rc)" || no "S4: prose quoting the live head silenced the guard (rc=$rc)"
no_pr_recorded "$dir" && ok "S4: nothing recorded" || no "S4: a decoy body still recorded/armed"

echo "== S5 (sanity): a body attesting the live head registers ready =="
dir=$(make_case s5-bound)
write_task_meta "$dir"
rc=$(register "$dir" FM_TEST_GH_HEAD="$HEAD" FM_TEST_GH_BODY="$(stamped "$HEAD")")
[ "$rc" -eq 0 ] && ok "S5: bound lane registered (rc=0)" || no "S5: a bound lane was refused (rc=$rc): $(cat "$dir/stderr")"
grep -qxF "pr=$URL" "$dir/home/state/task-a.meta" && ok "S5: pr= recorded" || no "S5: pr= not recorded"

echo "readiness-driver: failures=$failures"
[ "$failures" -eq 0 ]
