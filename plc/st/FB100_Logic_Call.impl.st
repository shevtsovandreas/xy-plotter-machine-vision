PlcHeartbeat := PlcHeartbeat + 2;
Reply := RCV_ESP_Buffer.TCP_ESP_RCV;
EspCommLostTimer(IN := NOT xEspReceiveNdr, PT := T#250MS);
IF xEspReceiveNdr THEN FeedbackSeen := TRUE; END_IF;
IF NOT xEspConnected OR EspCommLostTimer.Q THEN FeedbackSeen := FALSE; END_IF;
EspCommLost := NOT FeedbackSeen;
Vision.ActualX := UINT_TO_REAL(Reply.ResponseCoord_X) / 100.0;
Vision.ActualY := UINT_TO_REAL(Reply.ResponseCoord_Y) / 100.0;
Vision.Stationary := FeedbackSeen AND Reply.ResponseMotion.3 AND NOT Reply.ResponseMotion.2;
Jog := DB.ManMoveEast OR DB.ManMoveWest OR DB.ManMoveNorth OR DB.ManMoveSouth
    OR DB.ManMoveNEast OR DB.ManMoveNWest OR DB.ManMoveSEast OR DB.ManMoveSWest;

// Decide ownership before either command source can change state.
ScanOwner := DB.VisionScanCmd OR Vision.State <> 0;
FB400_Vision(Enable := DB.VisionScanCmd, Reply := Reply, Fresh := xEspReceiveNdr,
    LinkOK := FeedbackSeen, ActualX := Vision.ActualX, ActualY := Vision.ActualY,
    Conflict := Jog OR DB.HomeCmd OR DB.AutoCmd OR DB.CleanCmd OR DB.RcvDataFromPC
        OR ManualActive OR DB.ManualPenDn OR DB.TargetPenDn,
    TargetID := TargetID);

// Sole PLC writer of the target command. Keep an accepted scan target private in FB400.
ManualTime(IN := ManualActive, PT := T#120S);
IF ScanOwner THEN
    ManualActive := FALSE;
    DB.MoveToTargetCmd := FB400_Vision.MoveRequest;
    DB.TargetPenDn := FALSE;
    DB.ManualPenDn := FALSE;
    IF FB400_Vision.MoveRequest THEN
        DB.TargetX := Vision.ActiveX;
        DB.TargetY := Vision.ActiveY;
        DB.TargetMoveSpeed := FB400_Vision.FixedSpeed;
    END_IF;
ELSE
    IF DB.MoveToTargetCmd AND NOT ManualActive AND Reply.ResponseMotion.0 THEN
        DB.MoveToTargetCmd := FALSE;
    END_IF;
    IF DB.MoveToTargetCmd AND NOT ManualActive THEN
        ManualX := DB.TargetX;
        ManualY := DB.TargetY;
        ManualSpeed := DB.TargetMoveSpeed;
        ManualPen := DB.TargetPenDn;
        ManualActive := TRUE;
    END_IF;
    IF ManualActive THEN
        DB.TargetX := ManualX;
        DB.TargetY := ManualY;
        DB.TargetMoveSpeed := ManualSpeed;
        DB.TargetPenDn := ManualPen;
        IF NOT DB.MoveToTargetCmd OR ManualTime.Q OR EspCommLost OR NOT DB.MoveCmd
            OR DB.AutoCmd OR DB.HomeCmd OR Jog OR Reply.ResponseMotion.4 OR Reply.ResponseMotion.6
            OR ManualSpeed <= 0 OR NOT (ManualX >= 0 AND ManualX <= 655.35 AND ManualY >= 0 AND ManualY <= 655.35) THEN
            DB.StopCmd := TRUE;
        ELSIF xEspReceiveNdr AND Reply.ResponseTargetID = TargetID AND Reply.ResponseMotion.0
            AND Reply.ResponseMotion.1 AND Vision.Stationary AND NOT StartTarget.Q
            AND ABS(Vision.ActualX - ManualX) <= 0.02 AND ABS(Vision.ActualY - ManualY) <= 0.02 THEN
            DB.MoveToTargetCmd := FALSE;
            ManualActive := FALSE;
        END_IF;
    END_IF;
END_IF;

IF DB.AutoCmd OR (xEspHomeX AND xEspHomeY) THEN DB.HomeCmd := FALSE; END_IF;
IF Reply.ResponseLastContDone >= Drawing.TotalNumbContours THEN DB.AutoCmd := FALSE; END_IF;
IF DB.StopCmd OR DB.EstopCmd THEN
    DB.AutoCmd := FALSE;
    DB.HomeCmd := FALSE;
    DB.MoveToTargetCmd := FALSE;
    ManualActive := FALSE;
    DB.ScanArmed := FALSE;
END_IF;
StartTarget(CLK := DB.MoveToTargetCmd);
IF StartTarget.Q THEN
    TargetID := TargetID + 1;
    IF TargetID = 0 THEN TargetID := 1; END_IF;
END_IF;

FB300_ESP_Cmd(Enable := NOT DB.RcvDataFromPC, ContourTotalNum := Drawing.TotalNumbContours,
    PointsTotalNum := Drawing.TotalNumbPoints, TCP_Conn_Estab := xEspConnected,
    TCP_Snd_Done := xEspSendDone, TCP_Rcv_Ndr := xEspReceiveNdr, ConnLost := EspCommLost,
    TargetID := TargetID, ScanOwner := ScanOwner, ScanMove := FB400_Vision.MoveRequest,
    FixedSpeed := FB400_Vision.FixedSpeed,
    TCP_Snd_Req => xEspSendReq, TCP_Rcv_Req => xEspReceiveReq,
    SnsrHomeX => xEspHomeX, SnsrHomeY => xEspHomeY, SnsrLimitX => xSnsrLimitX, SnsrLimitY => xSnsrLimitY);

FB200_TCP_ESP(Enable := NOT DB.RcvDataFromPC, SndRequest := xEspSendReq, RcvRequest := xEspReceiveReq,
    Connected => xEspConnected, SndDone => xEspSendDone, RcvNdr => xEspReceiveNdr);