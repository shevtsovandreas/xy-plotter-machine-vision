# Start and monitor an automatic scan

[Home](../README.md) · [Setup](setup.md) · [State sequence](scan-sequence.md) · [Fault codes](error-handling.md)

Use this procedure for **mode 7**, a complete four-corner scan. The operator interface can be CODESYS or another authorized PLC client. The installed example uses an Ignition Perspective button. The button description and operating values below come from the operator workflow. No HMI project or button script is distributed here.

> **Before starting**  
> Use the installation's guarded commissioning procedure. Keep `DB.ScanArmed` false while checking the machine. Never clear a stop, override an input or set a verification flag simply to make a precondition pass.

## 1. Confirm commissioning

The following three BOOLs are **manual permissions**. [DB.st](../plc/st/DB.st) initializes all three to `TRUE` and the exported symbols permit writes. FB400 reads their values. It does not perform the tests, check a test date or remember who approved them. On a new installation, keep the flags false until a qualified person has completed and recorded the checks. Restrict who can write them.

| Flag | What to verify before authorizing it |
|---|---|
| `DB.WatchdogVerified` | Under controlled test conditions, interrupt valid commands during a test move. Check STEP and driver enable signals, PLC link-loss handling, the 400 ms ESP timeout and the absence of a restart on reconnection. Verify the actual stopping behavior separately. |
| `DB.CompletionVerified` | Verify a short move and an already-at-position target. Match command ID, accepted, complete, idle, final coordinates and subsequent release. Check actual travel against an independent reference. An echoed bit alone is insufficient. |
| `DB.InterlocksVerified` | Check the physical emergency-stop circuit, Stop, both home inputs, both limits, pen-up condition, conflicting command rejection and restart inhibition. Confirm input polarity and the actual drive response. |

## 2. Read the start preconditions

Read all values as one batch where possible. Require good quality for every result. Check that the current state is idle and that no other client is starting a job.

| PLC tag, all BOOL | Required | Purpose |
|---|---|---|
| `DB.WatchdogVerified` | TRUE | Operator authorization after link-loss checks |
| `DB.CompletionVerified` | TRUE | Operator authorization after motion-completion checks |
| `DB.InterlocksVerified` | TRUE | Operator authorization after interlock checks |
| `DB.MoveCmd` | TRUE | Permits motion when the other gates are satisfied |
| `DB.StopCmd` | FALSE | Normal stop is released. An active stop clears arming. |
| `DB.EstopCmd` | FALSE | PLC emergency-stop command is inactive. Check the physical circuit separately. |
| `DB.AutoCmd` | FALSE | Prevents drawing from competing with the scan |
| `DB.HomeCmd` | FALSE | Homing must have finished before the scan starts |
| `DB.MoveToTargetCmd` | FALSE | No manual target command may be outstanding |
| `DB.VisionScanCmd` | FALSE | There must be no outstanding scan request |

### Additional checks in the code

The button's ten conditions are only part of the start checks. Some failures are detected on the first active cycle, after the command has been accepted.

| Owner | Required condition for automatic motion |
|---|---|
| FB100 | `Vision.State = 0` before the new run. No active manual move, no jog direction, `DB.CleanCmd`, `DB.RcvDataFromPC`, `DB.ManualPenDn` and `DB.TargetPenDn` all false. The PC receive mode also disables the TCP blocks. |
| Python | Run a single instance with `--allow-targets`. Require `Vision.AllowTargets`, `Vision.Ready`, no `Vision.Error`, a nonzero session and a changing heartbeat. A valid, recent camera frame is required. |
| FB400 | Valid configuration, no local single-corner override, fresh ESP feedback, both home bits active, and absolute X and Y each within 0.02 mm of zero. The run latches the Python session. |
| Drive release | `Vision.Stationary` true, driver enable off, no outstanding acceptance or completion, ESP Stop released. The reported position must be in range. |
| ESP32 | Reference valid, both limit inputs clear, no trip or block, no error code, pen up, no E-stop and no active drawing. A scan command needs a nonzero target ID, permitted speed and travel and no jog, home or pen-down request. |

The eight jog inputs are `DB.ManMoveEast`, `DB.ManMoveWest`, `DB.ManMoveNorth`, `DB.ManMoveSouth`, `DB.ManMoveNEast`, `DB.ManMoveNWest`, `DB.ManMoveSEast` and `DB.ManMoveSWest`. The home sensors are feedback. Setting `HomeCmd` while starting a scan creates a conflict.

On a fresh ESP connection the controller starts tripped. With the machine in a controlled condition, establish valid communication with a neutral Stop, emergency stop released and all motion requests clear. Confirm fault release and establish home through the normal machine procedure before checking the start conditions. See [recovery](error-handling.md).

## 3. Write and verify the configuration

The **operator** column reproduces the working interface values. The **initial** column comes from the PLC declarations. FB400 copies the configuration when the request starts. Configure the next run while idle.

| Tag | IEC type | Operator | Initial | Accepted values and effect |
|---|---|---:|---:|---|
| `DB.VisionMode` | INT | 7 | 1 | 1–7. Mode 7 searches for the sheet and validates four corners. |
| `DB.TestSingleCorner` | BOOL | FALSE | FALSE | TRUE selects mode 5. The local FB400 flag can also force mode 5. |
| `DB.ScanClockwise` | BOOL | FALSE | FALSE | FALSE selects counterclockwise traversal in machine XY. TRUE selects clockwise. |
| `DB.ScanStepMM` | REAL | 30.0 | 20.0 | 2–30 mm. Nominal advance along a supported edge. Near corners the planner can shorten it. |
| `DB.ScanTolerance` | REAL | 1.0 | 0.5 | 0.1–1.0 mm. Maximum radial corner-centering error. The fixed edge threshold is 1.5 mm. |
| `DB.ScanSpeed` | INT | 3000 | 500 | 100–3000 mm/min. Feed setting used for scan targets. REV14 also rejects scan speeds above 3000. |

All six settings are validated or interpreted by the PLC. A maximum setting in the operator profile does not establish a safe feed for another machine. See [timing and step generation](communication.md).

## 4. Start once

1. Read the start tags, current state and previous result. Check all preconditions and ensure `DB.ScanArmed` is clear.
2. Check quality and freshness. Stop the attempt on any bad, uncertain, missing or stale value.
3. Write the six configuration values while idle.
4. Inspect the result of every write. Read the values back and compare them with the intended configuration. Recheck permissives before arming.
5. Write `DB.ScanArmed = TRUE` separately and confirm that the write succeeded.
6. Write `DB.VisionScanCmd = TRUE` once. Leave it asserted for the PLC to clear. Clearing it during the scan causes fault 102. Continually writing TRUE can request another run.
7. Observe acceptance through `Vision.Enable` or an active state, then monitor completion or error. A rejected request can go directly to state 11. Check the outcome even if the active state was too short to observe.

If the start write fails, the interface attempts to write `DB.ScanArmed = FALSE`. Check the disarm result. A client timeout leaves the actual command state uncertain. Read back arming, command, state and motion feedback before considering another start. Loss of arming during motion can abort a run.

## 5. Monitor the run

The table uses PLC symbol names. “UI” means the operator client. “Python” includes the vision service and its dashboard. The final `Paper...` fields are PLC results. Raw observation flags can clear when the measurement is consumed.

| Meaning | PLC symbol | IEC type | Writer | Reader and interpretation |
|---|---|---|---|---|
| Scan requested | `DB.VisionScanCmd` | BOOL | UI sets, FB400 clears | FB100, FB400 and UI. A request alone does not prove acceptance. |
| Armed | `DB.ScanArmed` | BOOL | UI sets, PLC clears | FB400 and UI. Required throughout a motion run. |
| Scan active | `Vision.Enable` | BOOL | FB400 | Python and UI. True outside states 0 and 11. |
| Completed | `DB.VisionScanDone` | BOOL | FB400 | UI. Includes successful test modes. |
| Scan error | `DB.VisionScanError` | BOOL | FB400 | UI. Check the error code. |
| Current scan state | `DB.VisionScanStep`, `Vision.State` | INT | FB400 | UI reads either. Python reads `Vision.State`. |
| Current phase | `Vision.Phase` | INT | FB400 | Python planner and UI |
| Selected mode | `Vision.Mode` | INT | FB400 | Python and UI. Check for an override. |
| Actual position | `Vision.ActualX`, `Vision.ActualY` | REAL | FB100 from ESP feedback | FB400, Python and UI, mm |
| Accepted target | `Vision.ActiveX`, `Vision.ActiveY` | REAL | FB400 | FB100, FB300, Python and UI. Current move in state 6, mm. |
| Candidate target | `Vision.TargetX`, `Vision.TargetY` | REAL | Python | FB400 and UI. Use the current committed result only, mm. |
| Candidate permits a move | `Vision.TargetValid` | BOOL | Python | FB400 and UI. Additional PLC checks still apply. |
| Edge detected | `Vision.EdgeDetected` | BOOL | Python | FB400 and UI |
| Edge centered | `Vision.EdgeCentered` | BOOL | Python | FB400 and UI |
| Corner detected | `Vision.CornerDetected` | BOOL | Python | FB400 and UI |
| Corner centered | `Vision.CornerCentered` | BOOL | Python | FB400 and UI |
| Saved corner count | `Vision.PaperCornerCount` | INT | FB400 | Python and UI, 0–4. Increments when a corner is saved. |
| Corner 1 | `Vision.C1X`, `Vision.C1Y` | REAL | FB400 | Python and UI, pen coordinates in mm |
| Corner 2 | `Vision.C2X`, `Vision.C2Y` | REAL | FB400 | Python and UI, mm |
| Corner 3 | `Vision.C3X`, `Vision.C3Y` | REAL | FB400 | Python and UI, mm |
| Corner 4 | `Vision.C4X`, `Vision.C4Y` | REAL | FB400 | Python and UI, mm |
| Sheet dimensions | `Vision.PaperWidth`, `Vision.PaperHeight` | REAL | FB400 | UI, mm |
| Sheet center | `Vision.PaperCenterX`, `Vision.PaperCenterY` | REAL | FB400 | UI, pen coordinates in mm |
| Orientation | `Vision.PaperOrientation` | REAL | FB400 | UI, degrees of C1→C2 from +X |
| Rectangle valid | `Vision.PaperCornersValid` | BOOL | FB400 | UI and Python |
| Scan fault code | `Vision.LastError` | INT | FB400 | Python and UI. See [fault codes](error-handling.md). |
| Vision health | `Vision.Ready`, `Vision.Error` | BOOL | Python | FB400 and UI. Independent of scan success. |
| Motion feedback lost | `FB100_Logic_Call.EspCommLost` | BOOL | FB100 | PLC and UI. Do not trust retained positions when true. |

For a fresh mode 7 result, observe the new run and require **Done true, ScanError false, count 4 and PaperCornersValid true**. A previously valid rectangle can survive a rejected start. A stale `Done` bit seen immediately after writing the command is not evidence of a new result.

## Optional Ignition Perspective button

The installed button uses `[default]DB/` as its base path. For example, `DB.ScanSpeed` maps to `[default]DB/ScanSpeed`. The Vision tag provider mapping is installation-specific.

- `system.tag.readBlocking()` reads the batch of prerequisites. The handler checks both quality and value before continuing.
- `system.tag.writeBlocking()` writes configuration and returns individual write results. Arming and starting are separate ordered writes. Failed configuration prevents arming. A failed start triggers the disarm attempt.
- `system.util.getLogger()` records rejected conditions and write failures so an operator can identify the failed step.

The same sequence works with direct CODESYS access or another client with the proper access rights. The PLC remains responsible for final motion authorization.
