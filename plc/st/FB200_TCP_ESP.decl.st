{attribute 'no_assign'}
FUNCTION_BLOCK FB200_TCP_ESP

VAR_INPUT
    Enable                 : BOOL;
    SndRequest             : BOOL;
    RcvRequest             : BOOL;
END_VAR

VAR_IN_OUT
END_VAR

VAR_OUTPUT
    Connected              : BOOL;
    SndDone                : BOOL;
    RcvNdr                 : BOOL;
END_VAR

VAR
    SSW                    : INT := 0;
    TCP_Con                : TCP_Con;
    Err                    : INT := 0;
    STEP_TIME              : TON;
    RETRY_TIME             : TON;
    TonStepQ               : BOOL;
    TonRetryQ              : BOOL;
	
    RtrigEnable            : R_TRIG;
    FtrigEnable            : F_TRIG;
    ComOk                  : BOOL := FALSE;
    SendCntr               : UINT := 0;
	
    TCP_Rcv                : TCP_Rcv;
    TCP_Snd                : TCP_Snd;
	
    fbClient               : NBS.TCP_Client;
    fbRead                 : NBS.TCP_Read;
    fbWrite                : NBS.TCP_Write;
    Connection             : NBS.IConnection;
    ipESP                  : NBS.IPv4Address := (ipAddress := '192.168.0.154');
	
    RxFrame                : TCP_ESP_RCV;
    Received               : UDINT;
    pBytes                 : POINTER TO BYTE;
    CrcWord                : WORD;
    iByte                  : INT;
    iBit                   : INT;
    LinkTime               : TON;
END_VAR