#!/usr/bin/env bash
# Live driver for the fm-lint cut-off sweep change.
# Drives the real bin/fm-lint.sh against disposable fixtures. A fake ShellCheck
# stands in only at the external tool boundary so a root can be SIGKILLed or
# fail deterministically; findings are also driven with the real ShellCheck.
set -u

WT={run-worktree}
EVID=~/.no-mistakes/evidence/01M8YPKFTDH6BWY7MBN3WJFK5R
LINT=$WT/bin/fm-lint.sh
BASE=$(mktemp -d "${TMPDIR:-/tmp}/fm-live.XXXXXX")
SUMMARY=$EVID/live-scenarios.txt
: > "$SUMMARY"
NFAIL=0
CASE=
cleanup() {
  local f d
  if [ -d "$BASE" ]; then
    for f in "$BASE"/*/telemetry.roots.tsv; do
      [ -f "$f" ] || continue
      d=$(basename "$(dirname "$f")")
      cp "$f" "$EVID/$d.roots.tsv" 2>/dev/null || true
    done
    for f in "$BASE"/*/telemetry.tsv; do
      [ -f "$f" ] || continue
      d=$(basename "$(dirname "$f")")
      cp "$f" "$EVID/$d.telemetry.tsv" 2>/dev/null || true
    done
  fi
  rm -rf "$BASE"
}
trap cleanup EXIT

say() { printf '%s\n' "$*" | tee -a "$SUMMARY"; }
okc() { printf '  PASS %s\n' "$*" >> "$SUMMARY"; }
badc() { printf '  FAIL %s\n' "$*" >> "$SUMMARY"; NFAIL=$((NFAIL + 1)); }
ck_rc() { # expected actual label
  if [ "$2" -eq "$1" ]; then okc "$3 (exit $2)"; else badc "$3 (exit $2, expected $1)"; fi
}
ck_has() { # text file label
  if grep -Fq -- "$1" "$2"; then okc "$3"; else badc "$3 (missing: $1)"; fi
}
ck_not() { # text file label
  if grep -Fq -- "$1" "$2"; then badc "$3 (unexpected: $1)"; else okc "$3"; fi
}
ck_grep() { # regex file label
  if grep -Eq -- "$1" "$2"; then okc "$3"; else badc "$3 (missing pattern: $1)"; fi
}
ck_empty() { # file label
  if [ ! -s "$1" ]; then okc "$2"; else badc "$2 (expected empty, got: $(tr '\n' ' ' < "$1"))"; fi
}
ck_nonempty() { # file label
  if [ -s "$1" ]; then okc "$2"; else badc "$2 (expected content)"; fi
}
ck_awk() { # awk-program file label
  if awk -F '\t' "$1" "$2" >/dev/null 2>&1; then okc "$3"; else badc "$3"; fi
}

make_stub() { # fakebin
  local fakebin=$1
  mkdir -p "$fakebin"
  cat > "$fakebin/shellcheck" <<'SH'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then
  printf 'ShellCheck - shell script analysis tool\nversion: 0.11.0\n'
  exit 0
fi
target=${!#}
targetbase=${target##*/}
printf '%s\n' "$target" >> "${STUB_LOG:-/dev/null}"
printf '%s\n' "$*" >> "${STUB_ARGS_LOG:-/dev/null}"
case "$targetbase" in
  *killed*) kill -KILL "$$" ;;
  *orphan*) kill -KILL "$PPID"; exit 0 ;;
  *broken*) printf 'shellcheck: %s: openBinaryFile: does not exist (No such file or directory)\n' "$target" >&2; exit 2 ;;
  *findings*) printf '\nIn %s line 2:\nx=$1\n  ^-- SC2086 (info): Double quote to prevent globbing and word splitting.\n' "$target"; exit 1 ;;
  *partialkill*) printf '\nIn %s line 2:\nx=$1\n  ^-- SC2086 (info): Double quote to prevent globbing and word splitting.\n' "$target"; kill -KILL "$$";; 
esac
exit 0
SH
  chmod +x "$fakebin/shellcheck"
}

make_skip_env() { # fakebin shard
  local fakebin=$1 shard=$2 real_env
  real_env=$(command -v env)
  cat > "$fakebin/env" <<SH
#!/usr/bin/env bash
[ "\${!#}" = $shard ] || exec "$real_env" "\$@"
for arg in "\$@"; do
  [ "\$arg" = --internal-worker ] || continue
  exit 2
done
exec "$real_env" "\$@"
SH
  chmod +x "$fakebin/env"
}

clean_root() { # path
  printf '#!/usr/bin/env bash\nexit 0\n' > "$1"
  chmod +x "$1"
}

# Case 1: a SIGKILLed root is a cut-off sweep, never findings, in both postures.
for posture in opt-out bounded; do
  CASE="1-$posture"
  say "SCENARIO 1 ($CASE): killed root is a cut-off sweep, not findings"
  d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
  clean_root "$d/ok.sh"; clean_root "$d/killed.sh"
  req=0; [ "$posture" = opt-out ] || req=1
  rc=0
  env -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
    FM_LINT_REQUIRE_BOUNDS="$req" FM_LINT_JOBS=1 \
    "$LINT" --telemetry "$d/telemetry.tsv" "$d/ok.sh" "$d/killed.sh" \
    >"$EVID/$CASE.log" 2>&1 || rc=$?
  log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv; tel=$d/telemetry.tsv
  ck_rc 75 "$rc" "run status is cut-off (75)"
  ck_has "CUT OFF:" "$log" "replayed output names the cut-off"
  ck_has "killed.sh was killed" "$log" "cut-off names the killed root"
  ck_has "SIGKILL, exit 137" "$log" "cut-off records the signal and exit status"
  ck_has "produced no lint verdict" "$log" "cut-off states no verdict was reached"
  ck_has "must be retried" "$log" "cut-off says the run must be retried"
  ck_has "sweep cut off: 1 of 2 root(s) produced no lint verdict" "$log" "summary reports the cut-off sweep"
  ck_not "SC2086" "$log" "no findings surfaced for the killed root"
  ck_not "sweep complete" "$log" "cut-off sweep never claims completion"
  ck_awk '$1=="end" && $3 ~ /killed\.sh$/ && $10=="cut-off" {f=1} END{exit !f}' "$roots" "sidecar classifies the killed root as cut-off"
  ck_grep $'^meta\tshellcheck_sweep\tcut-off$' "$roots" "sidecar records shellcheck_sweep=cut-off"
  ck_grep $'^meta\tresult_exit\t75$' "$roots" "sidecar records the cut-off exit status"
  ck_grep $'^shellcheck_sweep\tcut-off$' "$tel" "telemetry records shellcheck_sweep=cut-off"
  ck_awk '$1=="end" && $3 ~ /ok\.sh$/ && $10=="ok" {f=1} END{exit !f}' "$roots" "clean root keeps its ok verdict"
  say "  ($posture; log: $CASE.log)"
done

# Case 2: a findings-only sweep is still exit 1 and says so, driven by the real ShellCheck.
CASE=2-findings-real-shellcheck
say "SCENARIO 2 ($CASE): a findings-only sweep stays a completed exit-1 verdict"
d=$BASE/$CASE; mkdir -p "$d"
# shellcheck disable=SC2016 # fixture intentionally has an unquoted parameter
printf '#!/usr/bin/env bash\necho $x\n' > "$d/findings.sh"
chmod +x "$d/findings.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/findings.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv; tel=$d/telemetry.tsv
ck_rc 1 "$rc" "findings sweep exits 1"
ck_has "SC2086" "$log" "real ShellCheck finding is replayed"
ck_has "sweep complete: findings in 1 of 1 root(s)" "$log" "completed findings summary is printed"
ck_has "not a cut-off" "$log" "findings summary separates itself from a cut-off"
ck_grep $'^meta\tshellcheck_sweep\tfindings$' "$roots" "sidecar records shellcheck_sweep=findings"
ck_grep $'^meta\tresult_exit\t1$' "$roots" "sidecar records the findings exit status"
ck_grep $'^shellcheck_sweep\tfindings$' "$tel" "telemetry records shellcheck_sweep=findings"

# Case 3: a cut-off root in a sweep that also found issues is a retry, not a findings verdict.
CASE=3-mixed-cutoff-and-findings
say "SCENARIO 3 ($CASE): a cut-off root outranks findings but keeps their diagnostics"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/findings.sh"; clean_root "$d/killed.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/findings.sh" "$d/killed.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv; tel=$d/telemetry.tsv
ck_rc 75 "$rc" "mixed sweep exits 75"
ck_has "sweep cut off: 1 of 2 root(s) produced no lint verdict" "$log" "summary counts the cut-off root"
ck_has "killed.sh" "$log" "summary names the cut-off root"
ck_has "SC2086" "$log" "the other root's finding is not hidden"
ck_not "sweep complete" "$log" "mixed sweep never claims completion"
ck_grep $'^meta\tshellcheck_sweep\tcut-off$' "$roots" "sidecar keeps the mixed sweep a cut-off"
ck_grep $'^shellcheck_sweep\tcut-off$' "$tel" "telemetry keeps the mixed sweep a cut-off"

# Case 4: the cut-off summary counts and names every root with no verdict.
CASE=4a-cutoff-plus-failed
say "SCENARIO 4 ($CASE): cut-off summary counts and names a failed root too"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/killed.sh"; clean_root "$d/broken.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/killed.sh" "$d/broken.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
ck_rc 75 "$rc" "mixed cut-off and failed sweep exits 75"
ck_has "sweep cut off: 2 of 2 root(s) produced no lint verdict" "$log" "summary counts both roots with no verdict"
ck_has "killed.sh" "$log" "summary names the killed root"
ck_has "broken.sh" "$log" "summary names the failed root"
ck_not "never checked" "$log" "summary does not claim the failed root was never checked"
ck_grep $'^meta\tshellcheck_sweep\tcut-off$' "$roots" "sidecar keeps the mixed sweep a cut-off"

CASE=4b-cutoff-plus-never-begun
say "SCENARIO 4 ($CASE): cut-off summary counts a root whose worker never began"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"; make_skip_env "$fb" 1
clean_root "$d/killed.sh"; clean_root "$d/unstarted.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/killed.sh" "$d/unstarted.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv; tel=$d/telemetry.tsv
ck_rc 75 "$rc" "cut-off plus never-begun sweep exits 75"
ck_has "sweep cut off: 2 of 2 root(s) produced no lint verdict" "$log" "summary counts the never-begun root"
ck_has "killed.sh" "$log" "summary names the killed root"
ck_has "unstarted.sh" "$log" "summary names the never-begun root"
ck_grep $'^meta\tshellcheck_sweep\tcut-off$' "$roots" "sidecar keeps the mixed sweep a cut-off"
ck_grep $'^shellcheck_sweep\tcut-off$' "$tel" "telemetry keeps the mixed sweep a cut-off"

# Case 5: an incomplete sweep never reads as complete or as findings.
CASE=5a-findings-plus-failed
say "SCENARIO 5 ($CASE): a failed root keeps a findings sweep incomplete"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/findings.sh"; clean_root "$d/broken.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/findings.sh" "$d/broken.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
if [ "$rc" -ne 0 ] && [ "$rc" -ne 75 ]; then okc "incomplete sweep exits nonzero and not 75 (exit $rc)"; else badc "incomplete sweep exited $rc"; fi
ck_has "SC2086" "$log" "the finding is still replayed"
ck_has "reason=error:2" "$log" "the failed root is reported as a tool failure"
ck_not "sweep complete" "$log" "incomplete sweep never claims completion"
ck_grep $'^meta\tshellcheck_sweep\tincomplete$' "$roots" "sidecar records shellcheck_sweep=incomplete"

CASE=5b-never-begun
say "SCENARIO 5 ($CASE): a worker that dies before begin is never a clean sweep"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"; make_skip_env "$fb" 1
clean_root "$d/ok.sh"; clean_root "$d/unstarted.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/ok.sh" "$d/unstarted.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv; tel=$d/telemetry.tsv
ck_rc 2 "$rc" "worker with no result exits 2"
ck_has "worker produced no result" "$log" "dead worker is reported"
ck_grep $'^meta\troots_completed\t1$' "$roots" "sidecar keeps the completed root"
ck_grep $'^meta\troots_unfinished\t0$' "$roots" "never-begun root is not miscounted as unfinished"
ck_grep $'^meta\tshellcheck_sweep\tincomplete$' "$roots" "sidecar records shellcheck_sweep=incomplete"
ck_grep $'^shellcheck_sweep\tincomplete$' "$tel" "telemetry records shellcheck_sweep=incomplete"
ck_not "sweep complete" "$log" "never-begun root never produces a completed sweep"

CASE=5c-unfinished
say "SCENARIO 5 ($CASE): a worker that dies mid-root is never a clean sweep"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/ok.sh"; clean_root "$d/orphan.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/ok.sh" "$d/orphan.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
ck_rc 2 "$rc" "worker killed mid-root exits 2"
ck_has "worker produced no result" "$log" "dead worker is reported"
ck_grep $'^meta\troots_unfinished\t1$' "$roots" "sidecar records the unfinished root"
ck_grep $'^meta\troots_completed\t1$' "$roots" "sidecar keeps the completed root"
ck_grep $'^meta\tshellcheck_sweep\tincomplete$' "$roots" "unfinished root records shellcheck_sweep=incomplete"
ck_not "sweep complete" "$log" "unfinished root never produces a completed sweep"

# Case 6: bounded is the default on a capable host, with the unchanged 12 GiB cap.
CASE=6-bounds-default-capable
say "SCENARIO 6 ($CASE): bounds are the default on a capable host and keep the 12 GiB cap"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
for r in a b c d; do clean_root "$d/$r.sh"; done
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=2 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/a.sh" "$d/b.sh" "$d/c.sh" "$d/d.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv; tel=$d/telemetry.tsv
ck_rc 0 "$rc" "default bounded sweep is clean"
ck_has "per-root bounds enforced (default)" "$log" "default posture discloses enforced bounds"
ck_has "12582912 KiB address space per root" "$log" "default posture keeps the 12 GiB cap"
ck_has "1200s deadline" "$log" "default posture keeps the 1200s deadline"
ck_grep $'^meta\tbounds_enforced\t1$' "$roots" "sidecar records enforced bounds"
ck_grep $'^meta\tbounds_request\tdefault$' "$roots" "sidecar records the default posture"
ck_grep $'^meta\troot_memory_limit_kib\t12582912$' "$roots" "sidecar keeps the 12 GiB per-root cap"
ck_grep $'^meta\tshellcheck_sweep\tok$' "$roots" "clean sweep records shellcheck_sweep=ok"
ck_awk '$1=="end"{s[$4]=1} END{exit !(0 in s && 1 in s)}' "$roots" "the run used both shards"
for r in a b c d; do ck_has "$d/$r.sh" "$d/stub.log" "root $r.sh was linted under the two-shard run"; done

# Case 7: where bounds cannot be enforced the default discloses and still lints.
CASE=7-bounds-default-unenforceable
say "SCENARIO 7 ($CASE): unenforceable default discloses unbounded lint and still lints"
d=$BASE/$CASE; mkdir -p "$d/lone" "$d/fakebin"; fb=$d/fakebin; make_stub "$fb"
cp "$LINT" "$d/lone/fm-lint.sh"; chmod +x "$d/lone/fm-lint.sh"
clean_root "$d/clean.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 \
  "$d/lone/fm-lint.sh" --telemetry "$d/telemetry.tsv" "$d/clean.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
ck_rc 0 "$rc" "unenforceable default still lints and passes"
ck_has "linting unbounded" "$log" "default posture discloses unbounded lint"
ck_has "can exhaust memory and be killed" "$log" "disclosure warns a kill is possible"
ck_has "$d/clean.sh" "$d/stub.log" "root was actually linted"
ck_grep $'^meta\tbounds_enforced\t0$' "$roots" "sidecar records unbounded lint"
ck_grep $'^meta\tbounds_request\tdefault$' "$roots" "sidecar keeps the default posture"

# Case 8: one explicit opt-out, required-bounds refusal, and invalid values refused.
CASE=8a-opt-out
say "SCENARIO 8 ($CASE): the one explicit opt-out is disclosed and linted unbounded"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/clean.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/clean.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
ck_rc 0 "$rc" "opt-out run is clean"
ck_has "FM_LINT_REQUIRE_BOUNDS=0 opts out of per-root bounds" "$log" "opt-out is disclosed by name"
ck_has "linting unbounded" "$log" "opt-out discloses unbounded lint"
ck_has "$d/clean.sh" "$d/stub.log" "opt-out actually lints the root"
ck_grep $'^meta\tbounds_enforced\t0$' "$roots" "opt-out records unbounded lint"
ck_grep $'^meta\tbounds_request\topt-out$' "$roots" "sidecar records the opt-out posture"

CASE=8b-required-refusal
say "SCENARIO 8 ($CASE): required bounds refuse instead of linting uncapped"
d=$BASE/$CASE; mkdir -p "$d/lone" "$d/fakebin"; fb=$d/fakebin; make_stub "$fb"
cp "$LINT" "$d/lone/fm-lint.sh"; chmod +x "$d/lone/fm-lint.sh"
clean_root "$d/clean.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=1 \
  "$d/lone/fm-lint.sh" --telemetry "$d/telemetry.tsv" "$d/clean.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log
ck_rc 2 "$rc" "required-bounds refusal exits 2"
ck_has "bounds required but" "$log" "refusal names the missing enforcement"
ck_has "refusing to lint uncapped under FM_LINT_REQUIRE_BOUNDS=1" "$log" "refusal names the required-bounds rule"
ck_empty "$d/stub.log" "refusal never invoked ShellCheck for a root"

CASE=8c-invalid-value
say "SCENARIO 8 ($CASE): an unrecognized bounds value is refused, not guessed"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/clean.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_REQUIRE_BOUNDS=maybe \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/clean.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log
ck_rc 2 "$rc" "invalid bounds value exits 2"
ck_has "FM_LINT_REQUIRE_BOUNDS must be 1" "$log" "refusal names the accepted values"
ck_has "got maybe" "$log" "refusal echoes the invalid value"
ck_empty "$d/stub.log" "invalid bounds value never invoked ShellCheck for a root"

# Case 11: a kill that already emitted partial diagnostics is still a cut-off, not findings.
CASE=11-partial-diagnostics-kill
say "SCENARIO 11 ($CASE): a kill after partial diagnostics is still a cut-off, not findings"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
clean_root "$d/partialkill.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" \
  FM_LINT_JOBS=1 FM_LINT_REQUIRE_BOUNDS=0 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/partialkill.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
ck_rc 75 "$rc" "partial-diagnostic kill exits 75"
ck_has "SC2086" "$log" "the partial diagnostic is replayed"
ck_has "CUT OFF:" "$log" "the cut-off statement is still emitted"
ck_has "produced no lint verdict" "$log" "the cut-off says no verdict was reached"
ck_not "was not checked" "$log" "the cut-off does not deny the root was checked"
ck_not "sweep complete" "$log" "partial diagnostics never produce a completed findings sweep"
ck_grep $'^meta\tshellcheck_sweep\tcut-off$' "$roots" "sidecar keeps the partial-diagnostic kill a cut-off"
ck_grep $'^meta\tresult_exit\t75$' "$roots" "sidecar records the cut-off exit status"

# Case 10: source-following still requests external sources under the new default bounded posture.
CASE=10-source-following-under-default-bounds
say "SCENARIO 10 ($CASE): source-following still requests external sources under default bounds"
d=$BASE/$CASE; mkdir -p "$d"; fb=$d/fakebin; make_stub "$fb"
printf '#!/usr/bin/env bash\necho $x\n' > "$d/main.sh"
chmod +x "$d/main.sh"
rc=0
env -u FM_LINT_REQUIRE_BOUNDS -u FM_LINT_JOBS PATH="$fb:$PATH" STUB_LOG="$d/stub.log" STUB_ARGS_LOG="$d/args.log" \
  FM_LINT_JOBS=1 \
  "$LINT" --telemetry "$d/telemetry.tsv" "$d/main.sh" \
  >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log; roots=$d/telemetry.roots.tsv
ck_rc 0 "$rc" "explicit-path lint is clean"
ck_has "per-root bounds enforced (default)" "$log" "source-following ran under the default bounded posture"
ck_has "--external-sources" "$d/args.log" "explicit-path lint still requests external sources"
ck_grep $'^meta\tbounds_enforced\t1$' "$roots" "source-following run recorded enforced bounds"
ck_awk '$1=="end" && $10=="ok" {f=1} END{exit !f}' "$roots" "source-following root recorded its verdict"

# Case 9: the public --help contract documents the new statuses.
CASE=9-help-status-contract
say "SCENARIO 9 ($CASE): --help documents the cut-off, findings, and incomplete statuses"
d=$BASE/$CASE; mkdir -p "$d"
rc=0
"$LINT" --help >"$EVID/$CASE.log" 2>&1 || rc=$?
log=$EVID/$CASE.log
ck_rc 0 "$rc" "--help exits 0"
ck_has "75 is a cut-off" "$log" "help names exit 75 as the cut-off status"
ck_has "1 is a completed findings verdict" "$log" "help distinguishes findings at exit 1"
ck_has "sidecar records incomplete" "$log" "help documents the incomplete sidecar value"
ck_has "a root or shard worker that produced no" "$log" "help names the worker-failure exit-2 cause"

say ""
say "TOTAL FAILED CHECKS: $NFAIL"
[ "$NFAIL" -eq 0 ]
