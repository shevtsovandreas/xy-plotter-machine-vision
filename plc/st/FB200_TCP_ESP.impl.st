// State timers
STEP_TIME(IN := SSW = 3, PT := T#5000MS, Q  => TonStepQ);
LinkTime(IN := SSW = 2 AND NOT RcvNdr, PT := T#300MS);
RETRY_TIME(IN := SSW = 1, PT := T#5100MS, Q  => TonRetryQ);

// Detect communication enable and disable edges //
RtrigEnable(CLK := Enable);
FtrigEnable(CLK := Enable);

// Disconnect on communication enable/disable event or retry timeout
IF RtrigEnable.Q OR FtrigEnable.Q OR TonRetryQ OR LinkTime.Q THEN
    SSW := 3;
END_IF;

// Default commands
TCP_Con.Req := FALSE;
TCP_Snd.Req := FALSE;
TCP_Rcv.Req := FALSE;

// State machine
CASE SSW OF

    0:  // Initial step
        IF Enable THEN
            SSW := 1;
        END_IF;

    1:  // Establish connection
        TCP_Con.Req := TRUE;

        IF TCP_Con.Active THEN
            SSW := 2;

        ELSIF TCP_Con.Error THEN
            Err := Err + 1;
            SSW := 3;
        END_IF;

    2:  // Connected

        TCP_Con.Req := TRUE;
        TCP_Snd.Req := SndRequest;
        TCP_Rcv.Req := RcvRequest;
    
        IF NOT TCP_Con.Active OR TCP_Con.Error OR TCP_Snd.Error OR TCP_Rcv.Error THEN
            Err := Err + 1;
            SSW := 3;
        END_IF;
        
    3:  // Close connection
        TCP_Con.Req := FALSE;
        TCP_Snd.Req := FALSE;
        TCP_Rcv.Req := FALSE;
        
        IF TonStepQ THEN
            SSW := 0;
        END_IF;

ELSE

    SSW := 3;

END_CASE;

// TCP client
fbClient(
    xEnable       := TCP_Con.Req,
    xDone         => TCP_Con.Done,
    xBusy         => TCP_Con.Busy,
    xError        => TCP_Con.Error,
    eErrorID      => TCP_Con.ErrorID,
    itfIPAddress  := ipESP,
    uiPort        := 2001,
    xActive       => TCP_Con.Active,
    itfConnection => Connection
);

// Assemble a complete reply before replacing the live status.
IF NOT TCP_Rcv.Req THEN Received := 0; END_IF;
pBytes := ADR(RxFrame);
fbRead(
    xEnable       := TCP_Rcv.Req,
    xBusy         => TCP_Rcv.Busy,
    xError        => TCP_Rcv.Error,
    eErrorID      => TCP_Rcv.ErrorID,
    itfConnection := Connection,
    pData         := ADR(pBytes[Received]),
    udiSize       := SIZEOF(RxFrame) - Received,
    xReady        => TCP_Rcv.Ndr,
    udiCount      => TCP_Rcv.Len
);

// Send data to ESP
fbWrite(
    xExecute      := TCP_Snd.Req,
    xDone         => TCP_Snd.Done,
    xBusy         => TCP_Snd.Busy,
    xError        => TCP_Snd.Error,
    eErrorID      => TCP_Snd.ErrorID,
    itfConnection := Connection,
    pData         := ADR(SND_ESP_Buffer.TCP_ESP_SND),
    udiSize       := SIZEOF(SND_ESP_Buffer.TCP_ESP_SND),
    udiCount      => TCP_Snd.Len
);

RcvNdr := FALSE;
IF TCP_Rcv.Req AND TCP_Rcv.Ndr THEN
    Received := Received + TCP_Rcv.Len;
    IF Received = 28 AND SIZEOF(RxFrame) = 28 THEN
        CrcWord := WORD#16#FFFF;
        FOR iByte := 0 TO 25 DO
            CrcWord := CrcWord XOR BYTE_TO_WORD(pBytes[iByte]);
            FOR iBit := 1 TO 8 DO
                IF CrcWord.0 THEN
                    CrcWord := SHR(CrcWord, 1) XOR WORD#16#A001;
                ELSE
                    CrcWord := SHR(CrcWord, 1);
                END_IF;
            END_FOR;
        END_FOR;
        IF RxFrame.ResponseMagic = UINT#16#3656 AND RxFrame.ResponseCRC = WORD_TO_UINT(CrcWord)
            AND RxFrame.ResponseSequence = SND_ESP_Buffer.TCP_ESP_SND.CommandSequence
            AND RxFrame.ResponseLastContRcv <= 700 AND RxFrame.ResponseLastContDone <= 700 THEN
            RCV_ESP_Buffer.TCP_ESP_RCV := RxFrame;
            RcvNdr := TRUE;
        ELSE
            SSW := 3;
            Err := Err + 1;
        END_IF;
        Received := 0;
    ELSIF Received > 28 OR TCP_Rcv.Len = 0 THEN
        SSW := 3;
        Received := 0;
    END_IF;
END_IF;
IF TCP_Snd.Done AND TCP_Snd.Len <> 30 THEN SSW := 3; END_IF;
Connected := TCP_Con.Active AND SSW = 2;
SndDone := TCP_Snd.Done AND Connected;