#!/usr/bin/env bash
# Independent live drive of issue 8670's fix: a remote that resolves to the
# project's own local copy must never prove work landed.
# Builds throwaway git fixtures (bare origin, project clone, task worktree) and
# runs the real bin/fm-teardown.sh CLI against them. Expected results come from
# the issue's rule ("a local path must never be treated as a forge") and from
# git's own URL resolution, not from the implementation.
set -uo pipefail

ROOT=${FM_REPO_ROOT:?set FM_REPO_ROOT to the worktree}
TEARDOWN="$ROOT/bin/fm-teardown.sh"
BASE=$(mktemp -d "${TMPDIR:-/tmp}/fm-8670-drive.XXXXXX") || exit 1
trap 'rm -rf "$BASE"' EXIT
FAILED=0
PASSED=0

ok() { printf 'ok - %s\n' "$1"; PASSED=$((PASSED + 1)); }
no() { printf 'NOT OK - %s\n' "$1" >&2; FAILED=$((FAILED + 1)); }

new_case() {  # <name> -> echoes case dir, path in CASE
  local name=$1 dir fakebin
  dir="$BASE/$name"
  fakebin="$dir/fakebin"
  mkdir -p "$dir/state" "$dir/config" "$dir/data" "$fakebin"
  printf '#!/bin/sh\nexit 0\n' > "$fakebin/treehouse"
  printf '#!/bin/sh\nexit 0\n' > "$fakebin/tmux"
  cat > "$fakebin/gh-axi" <<'SH'
#!/bin/sh
case "${1:-} ${2:-}" in
  "pr list") printf 'count: 0\npull_requests[]: []\n'; exit 0 ;;
  "pr view") echo 'error: pull request not found' >&2; exit 1 ;;
esac
exit 0
SH
  printf '#!/bin/sh\nexit 0\n' > "$fakebin/no-mistakes"
  chmod +x "$fakebin/"*
  git init -q --bare "$dir/origin.git"
  git -C "$dir/origin.git" symbolic-ref HEAD refs/heads/main
  git init -q "$dir/project"
  git -C "$dir/project" -c user.email=t@t -c user.name=t commit -q --allow-empty -m baseline
  git -C "$dir/project" branch -M main
  git -C "$dir/project" remote add origin "$dir/origin.git"
  git -C "$dir/project" push -q origin main
  git -C "$dir/project" fetch -q origin
  git -C "$dir/project" worktree add -q -b fm/task-x1 "$dir/wt" main
  touch "$dir/state/.last-watcher-beat"
  mkdir -p "$dir/home"
  ln -s "$dir/project" "$dir/home/project"
  CASE=$dir
}

write_meta() {  # <case>
  local c=$1
  cat > "$c/state/task-x1.meta" <<EOF
window=firstmate:fm-task-x1
endpoint_task_id=task-x1
worktree=$c/wt
project=$c/project
kind=ship
mode=local-only
spawn_gen=8670-drive-task-x1
EOF
}

wt_commit() {  # <case> <msg>
  git -C "$1/wt" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$2"
}

run_teardown() {  # <case> [extra args] -> RC, stdout/stderr files
  local c=$1; shift
  env FM_GATE_REFUSE_BYPASS=1 FM_ROOT_OVERRIDE="$ROOT" \
      FM_STATE_OVERRIDE="$c/state" FM_DATA_OVERRIDE="$c/data" \
      FM_CONFIG_OVERRIDE="$c/config" FM_HOME="$c" \
      HOME="$c/home" \
      PATH="$c/fakebin:$PATH" \
      "$TEARDOWN" task-x1 "$@" > "$c/out" 2> "$c/err"
  RC=$?
}

fail_kept_state() {  # <case> <label>
  local c=$1 label=$2
  [ -f "$c/state/task-x1.meta" ] || no "$label: record was closed despite unmerged work"
  [ -d "$c/wt" ] || no "$label: worktree was removed"
  local head; head=$(git -C "$c/wt" rev-parse HEAD 2>/dev/null) || head=
  [ -n "$head" ] && git -C "$c/wt" show-ref --verify --quiet refs/heads/fm/task-x1 \
    || no "$label: task branch was deleted"
}

drive_refusal() {  # <form> <label>
  local form=$1 label=$2 c url
  new_case "refuse-$form"
  c=$CASE
  write_meta "$c"
  wt_commit "$c" "unmerged work for $form"
  case "$form" in
    path) url=$c/project ;;
    file) url="file://$c/project" ;;
    file_localhost) url="file://localhost$c/project" ;;
    file_encoded) url="file://${c}/%70roject" ;;
    file_encoded_sep) url="file://${c}%2Fproject" ;;
    file_authority) url="file://example.invalid$c/project" ;;
    colon_path) ln -s "$c/project" "$c/pro:ject"; url=$c/pro:ject ;;
    home) url='~/project' ;;
    alias_home)
      git -C "$c/project" config 'url.~/project.insteadOf' 'myproj:'
      url='myproj:'
      ;;
  esac
  git -C "$c/project" remote set-url origin "$url"
  # Sanity: git itself resolves this origin to the project's own repository.
  local resolved
  resolved=$(HOME="$c/home" git -C "$c/project" ls-remote --get-url origin 2>/dev/null) || resolved=
  # Push the task branch to that origin and record the tracking ref locally.
  HOME="$c/home" git -C "$c/wt" push -q origin fm/task-x1 2>"$c/push.err" \
    || { no "$label: fixture could not push to the origin git resolved ($resolved)"; return; }
  HOME="$c/home" git -C "$c/project" fetch -q origin
  # Confirm this is a self origin: the project's own branch moved.
  [ "$(git -C "$c/project" rev-parse fm/task-x1 2>/dev/null)" = "$(git -C "$c/wt" rev-parse HEAD)" ] \
    || no "$label: fixture origin is not the project's own copy"

  write_meta "$c"
  run_teardown "$c"
  if [ "$RC" -eq 1 ] && grep -q REFUSED "$c/err"; then
    ok "$label: unmerged work held only by the project's own origin is REFUSED ($(sed -n 's/^REFUSED: //p' "$c/err" | head -1))"
    fail_kept_state "$c" "$label"
  else
    no "$label: expected refusal, got exit $RC: $(cat "$c/err" | tr '\n' ' ')"
  fi
}

drive_refresh_refusal() {  # <form> <label>: push happened outside this clone
  local form=$1 label=$2 c url
  new_case "refresh-$form"
  c=$CASE
  write_meta "$c"
  wt_commit "$c" "work pushed from another copy"
  case "$form" in
    path) url=$c/project ;;
    file_localhost) url="file://localhost$c/project" ;;
    home) url='~/project' ;;
    alias_home)
      git -C "$c/project" config 'url.~/project.insteadOf' 'myproj:'
      url='myproj:' ;;
  esac
  git -C "$c/project" remote set-url origin "$url"
  # Someone else pushed the task branch to the project's own copy; this clone has
  # no tracking ref, so only a fetch could manufacture landed proof.
  git -C "$c/project" update-ref refs/heads/fm/task-x1 "$(git -C "$c/wt" rev-parse HEAD)"
  write_meta "$c"
  run_teardown "$c"
  if [ "$RC" -eq 1 ] && grep -q REFUSED "$c/err"; then
    ok "$label: work only on the project's own copy is REFUSED without a fetch"
  else
    no "$label: expected refusal, got exit $RC: $(cat "$c/err" | tr '\n' ' ')"
  fi
  if git -C "$c/wt" show-ref --verify --quiet refs/remotes/origin/fm/task-x1; then
    no "$label: the project's own origin was fetched into a tracking ref"
  else
    ok "$label: the self origin was never fetched"
  fi
  fail_kept_state "$c" "$label"
}

drive_distinct_remote_allow() {
  local c
  new_case distinct-remote
  c=$CASE
  write_meta "$c"
  wt_commit "$c" "pushed to a real remote"
  # origin.git is a distinct bare repository, not the project's own copy.
  git -C "$c/wt" push -q origin fm/task-x1
  git -C "$c/project" fetch -q origin
  run_teardown "$c"
  if [ "$RC" -eq 0 ]; then
    ok "a distinct local bare remote still proves the work landed (teardown exits 0)"
  else
    no "distinct local remote was treated as self-referencing: exit $RC: $(cat "$c/err" | tr '\n' ' ')"
  fi
  [ -f "$c/state/task-x1.meta" ] && no "distinct-remote: record kept after landed teardown" || true
}

drive_self_origin_merged_allow() {
  local c
  new_case self-merged
  c=$CASE
  write_meta "$c"
  wt_commit "$c" "merged work"
  git -C "$c/project" remote set-url origin "$c/project"
  git -C "$c/wt" push -q origin fm/task-x1
  git -C "$c/project" fetch -q origin
  git -C "$c/project" update-ref refs/heads/main "$(git -C "$c/wt" rev-parse HEAD)"
  run_teardown "$c"
  if [ "$RC" -eq 0 ]; then
    ok "work merged into local main still closes even with a self-referencing origin"
  else
    no "self-origin merged work was falsly refused: exit $RC: $(cat "$c/err" | tr '\n' ' ')"
  fi
}

printf '== issue 8670 live drive: self-referencing origin never proves landed ==\n'
drive_refusal path "plain path origin"
drive_refusal file "file:// origin"
drive_refusal file_localhost "file://localhost origin"
drive_refusal file_encoded "percent-encoded path origin"
drive_refusal file_encoded_sep "percent-encoded separator origin"
drive_refusal file_authority "file:// with ignored authority"
drive_refusal colon_path "plain local path containing a colon"
drive_refusal home "home-relative ~/origin"
drive_refusal alias_home "insteadOf alias resolving to ~/origin"
drive_refresh_refusal path "refresh: plain path origin"
drive_refresh_refusal file_localhost "refresh: file://localhost origin"
drive_refresh_refusal home "refresh: home-relative origin"
drive_refresh_refusal alias_home "refresh: insteadOf alias origin"
drive_distinct_remote_allow
drive_self_origin_merged_allow

printf '\n== summary: %s passed, %s failed ==\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
