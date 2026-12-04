# Live validation: killed ShellCheck sweep is a cut-off, not findings

Product: bin/fm-lint.sh (target 4573d1c9) driven with real ShellCheck 0.11.0
Fixtures: /tmp/fmlint-live.EPS8FN/fixtures (disposable), external SIGKILL delivered by kill-shellcheck.sh

## S1 unbounded posture: one real ShellCheck SIGKILLed from outside
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
{run-worktree}/bin/fm-lint.sh: line 330: 2584580 Killed                     "$FM_LINT_SHELLCHECK" "$@" -- "$path" > "$root_out" 2> "$root_err"
fm-lint: end /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh reason=cut-off rc=137 duration_ms=25 rss_kib=unavailable
fm-lint: CUT OFF: /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh was killed (SIGKILL, exit 137); this root produced no lint verdict, so this is not a findings report and the lint run must be retried
fm-lint.sh: sweep cut off: 1 of 2 root(s) produced no lint verdict (/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh); this is not a findings report, so the lint run must be retried.
--- sidecar
end	/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh	137	cut-off
end	/tmp/fmlint-live.EPS8FN/fixtures/clean.sh	0	ok
roots_completed=2
roots_unfinished=0
shellcheck_sweep=cut-off
result_exit=75
--- telemetry
shellcheck_sweep	cut-off
result_exit	75
```

## S2 bounded posture (FM_LINT_REQUIRE_BOUNDS=1, perl watchdog): same kill
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
fm-lint: end /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh reason=cut-off rc=137 duration_ms=130 rss_kib=unavailable
fm-lint: CUT OFF: /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh was killed (SIGKILL, exit 137); this root produced no lint verdict, so this is not a findings report and the lint run must be retried
fm-lint.sh: sweep cut off: 1 of 2 root(s) produced no lint verdict (/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh); this is not a findings report, so the lint run must be retried.
--- sidecar
bounds_enforced=1
timing_mechanism=perl
end	/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh	137	cut-off
end	/tmp/fmlint-live.EPS8FN/fixtures/clean.sh	0	ok
shellcheck_sweep=cut-off
result_exit=75
--- telemetry
shellcheck_sweep	cut-off
result_exit	75
```

## S3 clean sweep stays exit 0
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
--- sidecar
end	/tmp/fmlint-live.EPS8FN/fixtures/clean.sh	0	ok
shellcheck_sweep=ok
result_exit=0
--- telemetry
shellcheck_sweep	ok
result_exit	0
```

## S4 findings-only sweep stays exit 1 with finding diagnostics
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled

In /tmp/fmlint-live.EPS8FN/fixtures/findings.sh line 3:
rm $cmd
   ^--^ SC2086 (info): Double quote to prevent globbing and word splitting.

Did you mean:
rm "$cmd"

For more information:
  https://www.shellcheck.net/wiki/SC2086 -- Double quote to prevent globbing ...
fm-lint.sh: sweep complete: findings in 1 of 1 root(s); this is a lint verdict, not a cut-off.
--- sidecar
end	/tmp/fmlint-live.EPS8FN/fixtures/findings.sh	1	findings
shellcheck_sweep=findings
result_exit=1
--- telemetry
shellcheck_sweep	findings
result_exit	1
```

## S5 adversarial: findings root + SIGKILLed root in one sweep
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
{run-worktree}/bin/fm-lint.sh: line 330: 2593507 Killed                     "$FM_LINT_SHELLCHECK" "$@" -- "$path" > "$root_out" 2> "$root_err"
fm-lint: end /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh reason=cut-off rc=137 duration_ms=24 rss_kib=unavailable
fm-lint: CUT OFF: /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh was killed (SIGKILL, exit 137); this root produced no lint verdict, so this is not a findings report and the lint run must be retried

In /tmp/fmlint-live.EPS8FN/fixtures/findings.sh line 3:
rm $cmd
   ^--^ SC2086 (info): Double quote to prevent globbing and word splitting.

Did you mean:
rm "$cmd"

For more information:
  https://www.shellcheck.net/wiki/SC2086 -- Double quote to prevent globbing ...
fm-lint.sh: sweep cut off: 1 of 2 root(s) produced no lint verdict (/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh); this is not a findings report, so the lint run must be retried.
--- sidecar
end	/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh	137	cut-off
end	/tmp/fmlint-live.EPS8FN/fixtures/findings.sh	1	findings
shellcheck_sweep=cut-off
result_exit=75
--- telemetry
shellcheck_sweep	cut-off
result_exit	75
```

## S6 adversarial: SIGKILLed root + a root ShellCheck cannot open
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
{run-worktree}/bin/fm-lint.sh: line 330: 2593733 Killed                     "$FM_LINT_SHELLCHECK" "$@" -- "$path" > "$root_out" 2> "$root_err"
fm-lint: end /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh reason=cut-off rc=137 duration_ms=23 rss_kib=unavailable
fm-lint: end /tmp/fmlint-live.EPS8FN/fixtures/broken.sh reason=error:2 rc=2 duration_ms=14 rss_kib=unavailable
fm-lint: CUT OFF: /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh was killed (SIGKILL, exit 137); this root produced no lint verdict, so this is not a findings report and the lint run must be retried
shellcheck: /tmp/fmlint-live.EPS8FN/fixtures/broken.sh: openBinaryFile: does not exist (No such file or directory)
fm-lint.sh: sweep cut off: 2 of 2 root(s) produced no lint verdict (/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh, /tmp/fmlint-live.EPS8FN/fixtures/broken.sh); this is not a findings report, so the lint run must be retried.
--- sidecar
end	/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh	137	cut-off
end	/tmp/fmlint-live.EPS8FN/fixtures/broken.sh	2	error:2
shellcheck_sweep=cut-off
result_exit=75
--- telemetry
shellcheck_sweep	cut-off
result_exit	75
```

## S7 adversarial: shard worker dies mid-root (findings in the other shard)
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
bin/fm-lint.sh: line 1: 2595636 Killed                     fm_lint_run_worker "$1"

In /tmp/fmlint-live.EPS8FN/fixtures/findings.sh line 3:
rm $cmd
   ^--^ SC2086 (info): Double quote to prevent globbing and word splitting.

Did you mean:
rm "$cmd"

For more information:
  https://www.shellcheck.net/wiki/SC2086 -- Double quote to prevent globbing ...
fm-lint.sh: worker produced no result for shard 1.
--- sidecar
begin	/tmp/fmlint-live.EPS8FN/fixtures/orphan.sh		
begin	/tmp/fmlint-live.EPS8FN/fixtures/findings.sh		
end	/tmp/fmlint-live.EPS8FN/fixtures/findings.sh	1	findings
roots_begun=2
roots_completed=1
roots_unfinished=1
shellcheck_sweep=incomplete
result_exit=1
--- telemetry
shellcheck_sweep	incomplete
result_exit	1
```

## Before: same external SIGKILL against base commit 01ad11c8
```
fm-lint.sh: ShellCheck 0.11.0 (pinned 0.11.0)
fm-lint.sh: full ShellCheck extended analysis enabled
/tmp/fmlint-live.EPS8FN/basebin/fm-lint.sh: line 272: 2597342 Killed                     "$FM_LINT_SHELLCHECK" "$@" -- "$path" > "$root_out" 2> "$root_err"
fm-lint: end /tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh reason=signal:KILL rc=137 duration_ms=21 rss_kib=unavailable
--- sidecar
end	/tmp/fmlint-live.EPS8FN/fixtures/slowkilled.sh	137	signal:KILL
end	/tmp/fmlint-live.EPS8FN/fixtures/clean.sh	0	ok
result_exit=137
--- telemetry
result_exit	137
```
