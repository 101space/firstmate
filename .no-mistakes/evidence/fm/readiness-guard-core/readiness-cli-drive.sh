#!/usr/bin/env bash
# Disposable live drive of the real bin/fm-pr-check.sh readiness registration:
# a local fake `gh` serves the live pull request head and body, and the real
# script decides whether the lane is ready. Nothing here is a product fixture
# standing in for the script itself; only the forge boundary is synthesized.
set -u
REPO={run-worktree}
# shellcheck source=/dev/null
. "$REPO/tests/lib.sh"
export FM_GATE_REFUSE_BYPASS=1 FM_TEST_SEAM=1
unset FM_TASK_ID
PR_CHECK="$REPO/bin/fm-pr-check.sh"
CASE=$(mktemp -d /tmp/fm-live-drive/case.XXXXXX)
mkdir -p "$CASE/state" "$CASE/home/data" "$CASE/home/config" "$CASE/fakebin"
fm_git_identity fmtest fmtest@example.invalid
fm_git_init_commit "$CASE/wt"
git -C "$CASE/wt" update-ref refs/remotes/origin/main "$(git -C "$CASE/wt" rev-parse HEAD)"
fm_test_tasks_toml "$CASE/home/.tasks.toml"
printf '%s\n' '## In flight' '' '## Queued' '' '## Done' > "$CASE/home/data/backlog.md"
HEAD_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
HEAD_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
printf '%s\n' "$HEAD_A" > "$CASE/gh-head"
printf '%s\n' '<!-- no-mistakes-pipeline-attestation:v1 {"head_sha":"'"$HEAD_A"'"} -->' > "$CASE/gh-body"
fm_write_meta "$CASE/state/task-x1.meta" \
  "window=fm-task-x1" \
  "worktree=$CASE/wt" \
  "project=$CASE/project" \
  "kind=ship" \
  "mode=no-mistakes" \
  "pr_text=auto"
: > "$CASE/gh.log"
URL=https://github.com/example/repo/pull/9001
cat > "$CASE/fakebin/gh" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$CASE/gh.log"
case "\${1:-} \${2:-}" in
  "pr view")
    case " \$* " in
      *isDraft*) printf '%s\n' '{"isDraft":false}' ;;
      *headRefOid,body*)
        cat "$CASE/gh-head"
        cat "$CASE/gh-body"
        ;;
      *) exit 1 ;;
    esac
    ;;
  *) exit 1 ;;
esac
exit 0
SH
chmod +x "$CASE/fakebin/gh"

run_check() {  # <label>
  local label=$1 rc=0
  printf '\n=== %s ===\n' "$label"
  printf 'live head served: %s\nattestation in body: %s\n' \
    "$(cat "$CASE/gh-head")" \
    "$(sed -n 's/.*"head_sha":"\([0-9a-f]*\)".*/\1/p' "$CASE/gh-body")"
  PATH="$CASE/fakebin:$PATH" \
  FM_ROOT_OVERRIDE="$REPO" \
  FM_HOME="$CASE/home" \
  FM_STATE_OVERRIDE="$CASE/state" \
    bash "$PR_CHECK" task-x1 "$URL" || rc=$?
  printf 'exit=%s\n' "$rc"
  printf 'recorded pr=%s pr_head=%s\n' \
    "$(grep '^pr=' "$CASE/state/task-x1.meta" 2>/dev/null | tail -1 | cut -d= -f2-)" \
    "$(grep '^pr_head=' "$CASE/state/task-x1.meta" 2>/dev/null | tail -1 | cut -d= -f2-)"
  printf 'merge poll armed: %s\n' "$([ -f "$CASE/state/task-x1.check.sh" ] && echo yes || echo no)"
}

run_check "STEP 1: pipeline run stamped the live head A - lane should read ready"
printf '\n=== STEP 2: a hand-pushed commit moves the live head to B, body still attests A ===\n'
printf '%s\n' "$HEAD_B" > "$CASE/gh-head"
run_check "STEP 2: stale stamp after a hand push - lane must refuse"
printf '\n=== STEP 3: the pipeline re-runs and re-stamps the body at B ===\n'
printf '%s\n' '<!-- no-mistakes-pipeline-attestation:v1 {"head_sha":"'"$HEAD_B"'"} -->' > "$CASE/gh-body"
run_check "STEP 3: re-stamped body at live head B - lane should read ready again"

printf '\n=== forge calls this drive made ===\n'
cat "$CASE/gh.log"
printf '\ncase dir: %s\n' "$CASE"
