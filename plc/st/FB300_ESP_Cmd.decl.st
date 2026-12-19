FUNCTION_BLOCK FB300_ESP_Cmd

VAR_INPUT
    Enable                 : BOOL;
    ContourTotalNum        : UINT;
    PointsTotalNum         : UINT;
    TCP_Conn_Estab         : BOOL;
    TCP_Snd_Done           : BOOL;
    TCP_Rcv_Ndr            : BOOL;
    ConnLost               : BOOL;
    TargetID               : UINT;
    ScanOwner              : BOOL;
    ScanMove               : BOOL;
    FixedSpeed             : INT;
END_VAR

VAR_OUTPUT
    TCP_Snd_Req            : BOOL;
    TCP_Rcv_Req            : BOOL;
    SavedPointNum          : UINT;
    SnsrHomeX              : BOOL;
    SnsrHomeY              : BOOL;
    SnsrLimitX             : BOOL;
    SnsrLimitY             : BOOL;
    TargetCmdAck           : BOOL;
END_VAR

VAR_IN_OUT
END_VAR

VAR
    SSW                    : INT := 0;
    ErrPointNum            : INT := 0;
    NewContDone            : INT := 0;
    NewContRcvd            : INT := 0;
    PrevContDone           : INT := 0;
    PrevContRcvd           : INT := 0;
    CurrNumExpected        : UINT := 0;
    PrevNumExpected        : UINT := 0;
    CurrContForSend        : UINT := 0;
    PrevContForSend        : UINT := 0;
    IsFirstPointOfContour  : BOOL := FALSE;
    IsLastPointOfContour   : BOOL := FALSE;
    CurrCoordEsp           : ESP_Coord;
    EspZsw                 : ESP_Zsw;
    SAVE_TIMER             : TON;
    SAVE_T                 : TMR;
    RtrigConnLost          : R_TRIG;
	
    pBytes                 : POINTER TO BYTE;
    CrcWord                : WORD;
    iByte                  : INT;
    iBit                   : INT;
    TxSeq                  : UINT;
    DebugPointNum          : UINT;
    DebugFirstPoint        : BOOL;
    DebugPointFlags        : UINT;
END_VAR

VAR_TEMP
    i_cntr                 : INT;
    j_cntr                 : INT;
END_VAR

VAR CONSTANT
END_VAR