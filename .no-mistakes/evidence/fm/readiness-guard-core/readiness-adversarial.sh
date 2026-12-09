#!/usr/bin/env bash
set -u
REPO={run-worktree}
. "$REPO/tests/lib.sh"
export FM_GATE_REFUSE_BYPASS=1 FM_TEST_SEAM=1
unset FM_TASK_ID
CASE=$(mktemp -d /tmp/fm-adv.XXXXXX)
mkdir -p "$CASE/state" "$CASE/home/data" "$CASE/home/config" "$CASE/fakebin"
fm_git_identity fmtest fmtest@example.invalid
fm_git_init_commit "$CASE/wt" >/dev/null
git -C "$CASE/wt" update-ref refs/remotes/origin/main "$(git -C "$CASE/wt" rev-parse HEAD)"
fm_test_tasks_toml "$CASE/home/.tasks.toml"
printf '%s\n' '## In flight' '' '## Queued' '' '## Done' > "$CASE/home/data/backlog.md"
LIVE=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
STALE=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
printf '%s\n' "$LIVE" > "$CASE/gh-head"
fm_write_meta "$CASE/state/task-x1.meta" window=fm-task-x1 "worktree=$CASE/wt" "project=$CASE/project" kind=ship mode=no-mistakes pr_text=auto
cat > "$CASE/fakebin/gh" <<SH
#!/usr/bin/env bash
case "\${1:-} \${2:-}" in
  "pr view") case " \$* " in *isDraft*) echo '{"isDraft":false}' ;; *headRefOid,body*) cat "$CASE/gh-head"; cat "$CASE/gh-body" ;; *) exit 1 ;; esac ;;
  *) exit 1 ;;
esac
SH
chmod +x "$CASE/fakebin/gh"
probe() { local label=$1 rc=0
  printf '\n=== %s ===\nbody:\n%s\n' "$label" "$(cat "$CASE/gh-body")"
  PATH="$CASE/fakebin:$PATH" FM_ROOT_OVERRIDE="$REPO" FM_HOME="$CASE/home" FM_STATE_OVERRIDE="$CASE/state" \
    bash "$REPO/bin/fm-pr-check.sh" task-x1 https://github.com/example/repo/pull/9002 2>&1 | grep -v 'WATCHER DOWN\|supervision\|watcher\|●\|^$' || true
  printf 'exit=%s\n' "$rc"
}
printf '%s\n' "Prose quoting the live head $LIVE$\n\n<!-- no-mistakes-pipeline-attestation:v1 {\"head_sha\":\"$STALE\"} -->" > "$CASE/gh-body"
PATH="$CASE/fakebin:$PATH" FM_ROOT_OVERRIDE="$REPO" FM_HOME="$CASE/home" FM_STATE_OVERRIDE="$CASE/state" bash "$REPO/bin/fm-pr-check.sh" task-x1 https://github.com/example/repo/pull/9002 >/tmp/fm-adv.out 2>&1; echo "ADVERSARIAL 1 (prose names live head, record names stale) exit=$?"; grep -E '^error:' /tmp/fm-adv.out
printf '%s\n' "<!-- no-mistakes-pipeline-attestation:v1 {\"head_sha\":\"$LIVE\"} --> <!-- no-mistakes-pipeline-attestation:v1 {\"head_sha\":\"$STALE\"} -->" > "$CASE/gh-body"
PATH="$CASE/fakebin:$PATH" FM_ROOT_OVERRIDE="$REPO" FM_HOME="$CASE/home" FM_STATE_OVERRIDE="$CASE/state" bash "$REPO/bin/fm-pr-check.sh" task-x1 https://github.com/example/repo/pull/9002 >/tmp/fm-adv2.out 2>&1; echo "ADVERSARIAL 2 (two records, first names live) exit=$?"; grep -E '^error:|armed:' /tmp/fm-adv2.out
rm -rf "$CASE" /tmp/fm-adv.out /tmp/fm-adv2.out
