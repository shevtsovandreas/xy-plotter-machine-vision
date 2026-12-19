FUNCTION_BLOCK FB400_Vision
VAR_INPUT
    Enable                 : BOOL;
    LinkOK                 : BOOL;
    Conflict               : BOOL;
    Fresh                  : BOOL;
    Reply                  : TCP_ESP_RCV;
    ActualX                : REAL;
    ActualY                : REAL;
    TargetID               : UINT;
END_VAR
VAR_OUTPUT
    MoveRequest            : BOOL;
    FixedSpeed             : INT;
    TargetCmdAck           : BOOL;
    MoveComplete           : BOOL;
    CorrectionCount        : INT;
    CurrentEdge            : INT;
    PreviousState          : INT;
    TransitionReason       : STRING(64);
    LastErrorState         : INT;
END_VAR
VAR
    SSW                    : INT;
    BeforeState            : INT;
    Reason                 : STRING(64);
    Fault                  : INT;
    TestSingleCorner       : BOOL := FALSE;
    MotionMode             : BOOL;
    HasHeartbeat           : BOOL;
    LastHeartbeat          : UINT;
    Session                : UDINT;
    SavedFrame             : UDINT;
    StableX                : REAL;
    StableY                : REAL;
    Stops                  : INT;
    Completions            : INT;
    Acknowledged           : BOOL;
    AtPosition             : BOOL;
    Released               : BOOL;
    AllowMotion            : BOOL;
    NewTarget              : BOOL;
    SnapValid              : BOOL;
    TravelOK               : BOOL;
    ValidDirection         : BOOL;
    CornerOK               : BOOL;
    NextPhase              : INT;
    Moves                  : INT;
    Index                  : INT;
    DeltaX                 : REAL;
    DeltaY                 : REAL;
    Distance2              : REAL;
    Turn                   : REAL;
    CX                     : REAL;
    CY                     : REAL;
    HeartbeatTime          : TON;
    SearchTime             : TON;
    ScanTime               : TON;
    MoveTime               : TON;
    AckTime                : TON;
    StopTime               : TON;
    SettleTime             : TON;
    MeasureTime            : TON;
    CommitTime             : TON;
    EventHead              : INT;
    Cycle                  : UDINT;
    EventCycle             : ARRAY[0..63] OF UDINT;
    EventFrom              : ARRAY[0..63] OF INT;
    EventTo                : ARRAY[0..63] OF INT;
    EventError             : ARRAY[0..63] OF INT;
    EventReason            : ARRAY[0..63] OF STRING(64);
    EventRequest           : ARRAY[0..63] OF UDINT;
    EventActual            : ARRAY[0..63] OF ESP_Coord;
    EventTarget            : ARRAY[0..63] OF ESP_Coord;
    EventAck               : ARRAY[0..63] OF BOOL;
    EventComplete          : ARRAY[0..63] OF BOOL;
END_VAR