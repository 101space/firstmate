# Live validation: two upstream internal repairs (branch fix/upstream-bin-repairs)

All scenarios were driven against the real product scripts from this worktree in
throwaway lab homes minted with `bin/fm-lab-home.sh create` (removed afterwards).
No operator fleet state, default Herdr/tmux session, or credential store was
touched.

## Repair 1 — a marked send mints its correlation id without openssl

Command shape (real CLI, real secondmate metadata, synthetic `PATH` sandbox that
only hides the hashing tools):

```
env -u ... PATH=<sandbox> FM_HOME=<lab> bin/fm-send.sh fm-domain "audit the build ..."
```

* `openssl-absent-send.log` — current tree, PATH without `openssl` (`shasum`
  present). Exit 0, durable inbox record carries `corr=e36a326cfce2aea9`, and a
  16-hex pending-reply record exists.
* `sha256sum-only-send.log` — current tree, PATH without `openssl` and without
  `shasum` (`sha256sum` only). Exit 0, `corr=bbb0e698c6e2260f`, pending-reply
  record `bbb0e698c6e2260f`.
* `base-commit-openssl-absent-send.log` — same command against base commit
  `46b4651`'s scripts. Reproduces the reported failure verbatim:
  `raw: unbound variable` → `failed to create parent pending-reply expectation`,
  exit 1, no pending-reply record, no inbox record.

## Repair 2 — merging a local-only task no longer deadlocks on its own control lock

Fixture per scenario: disposable bare origin + project checkout + worktree on
`fm/local-task` with an approved commit, a lab home whose
`state/local-task.meta` is `kind=ship mode=local-only` with no
`local_done_head`, and a live holder process that really holds
`state/.control-local-task.lock`. The gate caller is the real
`bin/fm-pr-check.sh` in its merge-time mode:

```
env FM_HOME=<lab> FM_PR_CHECK_MERGE=1 FM_MERGE_HOLDS_CONTROL_LOCK=1 \
  <holder holds state/.control-local-task.lock> bin/fm-pr-check.sh local-task <pr-url>
```

* `gate-control-locked.log` — current tree, control lock held by the caller.
  Exit 0, `armed: state/local-task.check.sh`, and
  `local_done_head=<approved X>` published into the live metadata.
* `gate-meta-lock-held.log` — adversarial: caller additionally holds the live
  metadata lock. The gate still refuses (`local-only done head could not be
  recorded ...`) and publishes nothing, proving `control-locked` skips only the
  control lock and still takes the metadata lock.
* `gate-meta-lock-released.log` — same fixture after the metadata lock is
  released: exit 0 and the head is pinned once.
* `gate-base-commit.log` — base commit `46b4651` under the held control lock
  refuses with the same `local-only done head could not be recorded` error and
  pins nothing: the reported self-deadlock, reproduced.

## Repository tests touched by the change

`bash tests/fm-merge-local.test.sh` → 9/9 ok (including
`control-locked done recording skips only the control lock and publishes the head once`).

`bash tests/fm-pending-reply.test.sh` → all ok (including
`the correlation id falls back to an available hasher without openssl`).
