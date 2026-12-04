# Presence-markers test: the shipped fixture failed against the shipped reader

`tests/fm-calm-pi-extension.test.sh` at the target commit writes `state/<id>.busy-state`
records for the extension-level presence check but no `state/<id>.busy-gen` sidecars.
The reader in the same commit binds each record to the worker's armed gen (the final
review fix), so every fixture record classified as unarmed and the banner drew nothing.

First run of the checked-in test file at the target commit (unmodified):

```
$ FM_PI_PACKAGE_DIR=$LAB/pi-package bash tests/fm-calm-pi-extension.test.sh
...
not ok - Pi Calm working-spaceship checks failed: file:///tmp/fm-calm-pi-extension.eya284/working-spaceship/[eval1]:39
Error: the home's busy-state records produced 0 presence markers instead of one per busy worker
```

Reproduction with a temporary copy of the test that keeps the new reader assertions
but drops only the busy-gen fixture writes (so the copy models the shipped fixture):

```
$ FM_PI_PACKAGE_DIR=$LAB/pi-package bash tests/fm-calm-presence-regression.test.sh
not ok - Pi Calm working-spaceship checks failed: file:///tmp/fm-calm-pi-extension.DZPrEW/working-spaceship/[eval1]:39
```

After adding the armed-gen sidecars to every fixture worker (and adding one busy worker
whose armed gen differs plus one with no armed gen, both expected to draw nothing), the
same file passes:

```
$ FM_PI_PACKAGE_DIR=$LAB/pi-package bash tests/fm-calm-pi-extension.test.sh
ok - Pi Calm spaceship variant ... draws one > presence marker per live worker ... with a bare banner when nothing is running; ...
FM_TEST_COMPLETE
EXIT=0
```

`FM_PI_PACKAGE_DIR` points at a throwaway package shim for the machine's installed Pi
1.7.0 (its hoisted `node_modules` layout differs from the suite's npm-root default).
The local machine has no `tmux`, so the suite's tmux-driven interactive E2E cases skip;
the live pty run in `live/` covers the same running-product surface for this change.
