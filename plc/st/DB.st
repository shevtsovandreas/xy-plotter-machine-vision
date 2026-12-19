{attribute 'qualified_only'}
VAR_GLOBAL
	
    RcvDataFromPC          : BOOL := FALSE;   // Receive new data from PC
    AutoCmd                : BOOL := FALSE;   // Start automatic operation
    MoveCmd                : BOOL := TRUE;   // Enable move
    HomeCmd                : BOOL := FALSE;   // Start homing sequence
    MoveToTargetCmd        : BOOL := FALSE;   // Start moving to target (during manual mode)
    StopCmd                : BOOL := TRUE;   // Stop current operation
    EstopCmd               : BOOL := FALSE;   // Emergency stop command
    CleanCmd               : BOOL := FALSE;   // Clear ESP32 point buffer
    
    ManualPenDn            : BOOL := FALSE;   // Move pen to down position manually
    ManMoveNorth           : BOOL := FALSE;   // Manual movement commands
    ManMoveNEast           : BOOL := FALSE;
    ManMoveEast            : BOOL := FALSE;
    ManMoveSEast           : BOOL := FALSE;
    ManMoveSouth           : BOOL := FALSE;
    ManMoveSWest           : BOOL := FALSE;
    ManMoveWest            : BOOL := FALSE;
    ManMoveNWest           : BOOL := FALSE;
    ManMoveSpeed           : INT := 3000;
	
    TargetX                : REAL := 0;   // Move to point (during manual mode)
    TargetY                : REAL := 0;
    TargetMoveSpeed        : INT := 3000;
    TargetPenDn            : BOOL := FALSE;
	
    VisionScanCmd          : BOOL := FALSE;
    VisionScanDone         : BOOL := FALSE;
    VisionScanError        : BOOL := FALSE;
    VisionScanStep         : INT := 0;
	
    VisionMode             : INT := 1;   // 1..7
    TestSingleCorner       : BOOL := FALSE;
    ScanClockwise          : BOOL := FALSE;
    ScanStepMM             : REAL := 20.0;
    ScanTolerance          : REAL := 0.5;
    ScanSpeed              : INT := 500;
    WatchdogVerified       : BOOL := TRUE;   // Local commissioning permissions only
    CompletionVerified     : BOOL := TRUE;
    InterlocksVerified     : BOOL := TRUE;
    ScanArmed              : BOOL := FALSE;   // One run
END_VAR