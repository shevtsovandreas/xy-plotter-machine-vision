PROGRAM FB100_Logic_Call
VAR
    PlcHeartbeat           : UDINT;
    xEspConnected          : BOOL;
    xEspSendDone           : BOOL;
    xEspReceiveNdr         : BOOL;
    xEspSendReq            : BOOL;
    xEspReceiveReq         : BOOL;
    xEspHomeX              : BOOL;
    xEspHomeY              : BOOL;
    xSnsrLimitX            : BOOL;
    xSnsrLimitY            : BOOL;
    EspCommLostTimer       : TON;
    EspCommLost            : BOOL := TRUE;
    FeedbackSeen           : BOOL;
    ScanOwner              : BOOL;
    Jog                    : BOOL;
    ManualActive           : BOOL;
    ManualTime             : TON;
    ManualX                : REAL;
    ManualY                : REAL;
    ManualSpeed            : INT;
    ManualPen              : BOOL;
    StartTarget            : R_TRIG;
    TargetID               : UINT;
    Reply                  : TCP_ESP_RCV;
    FB200_TCP_ESP          : FB200_TCP_ESP;
    FB300_ESP_Cmd          : FB300_ESP_Cmd;
    FB400_Vision           : FB400_Vision;
END_VAR