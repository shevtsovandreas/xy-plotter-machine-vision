{attribute 'linkalways'}
{attribute 'qualified_only'}
VAR_GLOBAL
    // PLC to Python
    Enable                 : BOOL;
    DetectEdge             : BOOL;
    DetectCorner           : BOOL;
    CornerSaved            : BOOL;
    ResetTracking          : BOOL;
    Clockwise              : BOOL;
    Stationary             : BOOL;
    PaperCornersValid      : BOOL;
    State                  : INT;
    Mode                   : INT;
    Phase                  : INT;
    SearchIndex            : INT;
    PaperCornerCount       : INT;
    LastError              : INT;
    RequestID              : UDINT;
    ActualX                : REAL;
    ActualY                : REAL;
    DirX                   : REAL;
    DirY                   : REAL;
    StepMM                 : REAL;
    Tolerance              : REAL;
    ActiveX                : REAL;
    ActiveY                : REAL;
    C1X                    : REAL;
    C1Y                    : REAL;
    C2X                    : REAL;
    C2Y                    : REAL;
    C3X                    : REAL;
    C3Y                    : REAL;
    C4X                    : REAL;
    C4Y                    : REAL;

    // Python to PLC
    Ready                  : BOOL;
    Error                  : BOOL;
    ResetTrackingAck       : BOOL;
    PaperDetected          : BOOL;
    EdgeDetected           : BOOL;
    EdgeCentered           : BOOL;
    CornerDetected         : BOOL;
    CornerCentered         : BOOL;
    TargetValid            : BOOL;
    AllowTargets           : BOOL;
    Heartbeat              : UINT;
    Kind                   : INT;
    AckID                  : UDINT;
    ResultID               : UDINT;
    FrameID                : UDINT;
    SessionID              : UDINT;
    PoseX                  : REAL;
    PoseY                  : REAL;
    EdgeAngle              : REAL;
    OffsetX                : REAL;
    OffsetY                : REAL;
    TargetX                : REAL;
    TargetY                : REAL;
    TangentX               : REAL;
    TangentY               : REAL;
    OutX                   : REAL;
    OutY                   : REAL;
    Width                  : REAL;
    Height                 : REAL;
    CenterX                : REAL;
    CenterY                : REAL;
    Orientation            : REAL;

    // Committed by PLC, preserved until the next start
    PaperCorners           : ARRAY[1..4] OF PaperCorner;
    PaperWidth             : REAL;
    PaperHeight            : REAL;
    PaperOrientation       : REAL;
    PaperCenterX           : REAL;
    PaperCenterY           : REAL;
END_VAR