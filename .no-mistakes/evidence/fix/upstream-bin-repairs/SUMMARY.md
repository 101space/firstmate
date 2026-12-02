# Live validation: two upstream-ready internal repairs

Branch `fix/upstream-bin-repairs`, base `865424b`, target `073bd42`.
All scenarios were driven against the real product entrypoints (`bin/fm-send.sh`,
`bin/fm-pr-check.sh`, `bin/fm-merge-local.sh`) in disposable marked lab homes
(`bin/fm-lab-home.sh create`) with throwaway git repositories under `/tmp`.
The host itself has no `openssl` on PATH, so repair 1's target host class is the
live environment, not an emulation.

| # | Scenario | Result | Evidence |
|---|----------|--------|----------|
| 1 | A marked secondmate steer on an openssl-less host mints a 16-hex correlation id and delivers | pass | `scenario-1-2-marked-send-transcript.log` (`no-openssl`), `no-openssl-pending-reply-record.txt`, `no-openssl-inbox-record.msg` |
| 2 | The same send with `openssl` and `shasum` absent (only `sha256sum`) still mints the id | pass | `scenario-1-2-marked-send-transcript.log` (`no-openssl-no-shasum`), `no-openssl-no-shasum-*` |
| 2b | With no hashing tool at all the send refuses loudly with no partial state (documented boundary) | pass | `scenario-1-2-marked-send-transcript.log` (`no-openssl-no-shasum-no-sha256sum`) |
| 3 | The base commit's product reproduces the reported failure on the same host | pass (reproduced) | `scenario-3-prefix-reproduction.log` |
| 4a | The merge gate while the merge's control lock is held, without the marker, still refuses | pass (reproduced) | `scenario-4-6-local-only-merge-gate.log` (`repro-without-marker`) |
| 4b | The same gate with the merge's exported `FM_MERGE_HOLDS_CONTROL_LOCK` marker records the local-only done head | pass | `scenario-4-6-local-only-merge-gate.log` (`merge-under-control-lock`), `scenario-4b-local-task.meta.txt` |
| 5 | Adversarial: marker set but a concurrent metadata writer holds the task's metadata lock — the gate refuses and publishes nothing | pass | `scenario-5-metadata-lock-guard.log`, `scenario-5-local-task.meta.txt` |
| 6 | The ordinary local-only landing still lands the pinned head | pass | `scenario-4-6-local-only-merge-gate.log` (`fm-merge-local.sh`) |

Targeted regression test files (run on this openssl-less host):

- `tests/fm-merge-local.test.sh` — `targeted-tests-fm-merge-local.log` (includes
  the new `control-locked` case).
- `tests/fm-pending-reply.test.sh` — `targeted-tests-fm-pending-reply.log`
  (runs the marked-send path through the real `bin/fm-send.sh`).

Every lab home, git fixture and temporary copy was removed in the same run; the
only surviving files are these evidence artifacts.
