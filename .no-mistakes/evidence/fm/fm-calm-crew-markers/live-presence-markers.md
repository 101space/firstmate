# Live presence markers: real Pi TUI against a disposable lab home

Driver: `python3 drive.py <lab>` in a pty with a 120x32 grid (`TIOCSWINSZ` set before exec),
running the machine's installed `pi` 1.7.0 with the checked-out `.pi/extensions/fm-calm.ts`
(`config/calm=on`, `config/calm-ship=spaceship`) on an isolated `FM_HOME=$LAB/home` and an
offline synthetic provider. No real fleet home, credential, or default session was touched.

Each snapshot is the reconstructed terminal screen after the phase; only the banner rows and
footer are quoted here. Full screens are in `live/<file>`.

## 01-idle-two-busy-workers

idle, 2 armed busy workers; a busy record with a stale gen and a busy record with no armed gen are present but unbound; one idle and one unknown record too. Expected: 2 marks.

```
.  . (|) .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  . >. >
 .*. |^| .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*.
```

## 02-idle-after-live-record-added

idle, after writing a third armed busy-state record while Pi was running and waiting past one ~11s slow refresh tick. Expected: 3 marks.

```
.  .  .  .  . (|) .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  . >. >. >
*. .*. .*. .*.|^|. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .
```

## 03-working-warp

one turn in flight: the banner warps (single-row compact saucer). Expected: no marks (idle-only band).

```
.- -.- -.- -.- -.-=( * ).- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -.- -
```

## 04-idle-after-settle

back to idle after the turn settled. Expected: 3 marks again.

```
.  .  .  .  .  .  .  .  .  . (|) .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  . >. >. >
.*. .*. .*. .*. .*. .*. .*. .|^|.*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*.
```

## 05-idle-after-gen-mismatch

idle, after re-arming alpha's gen so its busy record no longer matches. Expected: 2 marks (alpha's mark drops).

```
.  .  .  .  .  .  .  .  .  .  .  .  . (|) .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  .  . >. >
 .*. .*. .*. .*. .*. .*. .*. .*. .*. .|^|.*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*. .*.
```

Marker cells render after `\x1b[39m` (terminal default foreground) with no colour of
their own, confirmed in `live/pi-pty-raw.log`.

`live/driver-steps.log` records the wall-clock time, marker counts, and banner rows of every snapshot.
