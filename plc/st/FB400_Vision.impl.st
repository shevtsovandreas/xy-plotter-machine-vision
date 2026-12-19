Cycle := Cycle + 1;
BeforeState := SSW;
Fault := 0;
NewTarget := FALSE;
IF Vision.Heartbeat <> LastHeartbeat THEN HasHeartbeat := TRUE; END_IF;
HeartbeatTime(IN := Vision.Heartbeat = LastHeartbeat, PT := T#1S);
LastHeartbeat := Vision.Heartbeat;
IF HeartbeatTime.Q THEN HasHeartbeat := FALSE; END_IF;
ScanTime(IN := SSW <> 0, PT := T#20M);
SearchTime(IN := SSW <> 0 AND (Vision.Phase = 1 OR (Vision.Phase = 0 AND NextPhase = 1)), PT := T#6M);
MoveTime(IN := SSW = 6, PT := T#60S);
AckTime(IN := SSW = 6 AND NOT Acknowledged, PT := T#2S);
StopTime(IN := SSW = 60 OR SSW = 61, PT := T#4S);
SettleTime(IN := SSW = 61, PT := T#300MS);
CommitTime(IN := SSW = 64 AND Vision.FrameID <> SavedFrame, PT := T#150MS);
MeasureTime(IN := SSW >= 62 AND SSW <= 64, PT := T#8S);

TargetCmdAck := LinkOK AND Reply.ResponseMotion.0 AND Reply.ResponseTargetID = TargetID;
Released := Vision.Stationary AND NOT Reply.ResponseZswByte1.2 AND NOT Reply.ResponseMotion.0 AND NOT Reply.ResponseMotion.1;
AtPosition := ABS(ActualX - Vision.ActiveX) <= 0.02 AND ABS(ActualY - Vision.ActiveY) <= 0.02;
AllowMotion := DB.ScanArmed AND DB.WatchdogVerified AND DB.CompletionVerified AND DB.InterlocksVerified
    AND Vision.AllowTargets AND DB.MoveCmd AND NOT DB.StopCmd AND NOT DB.EstopCmd;
SnapValid := SSW = 64 AND Vision.ResultID <> 0 AND Vision.ResultID = Vision.RequestID AND Vision.AckID = Vision.RequestID
    AND Vision.FrameID <> SavedFrame AND NOT Vision.ResetTrackingAck
    AND ABS(Vision.PoseX - ActualX) <= 0.01 AND ABS(Vision.PoseY - ActualY) <= 0.01;
IF SnapValid THEN
    DeltaX := Vision.TargetX - ActualX;
    DeltaY := Vision.TargetY - ActualY;
    Distance2 := DeltaX * DeltaX + DeltaY * DeltaY;
    TravelOK := Vision.TargetX >= 0.0 AND Vision.TargetX <= 262.65 AND Vision.TargetY >= 0.0 AND Vision.TargetY <= 274.35;
    ValidDirection := ABS(Vision.TangentX * Vision.TangentX + Vision.TangentY * Vision.TangentY - 1.0) < 0.01
        AND ((Vision.DirX = 0 AND Vision.DirY = 0) OR Vision.DirX * Vision.TangentX + Vision.DirY * Vision.TangentY > 0.98);
END_IF;

IF SSW <> 0 AND SSW <> 11 THEN
    IF DB.EstopCmd THEN Fault := 101;
    ELSIF NOT Enable THEN Fault := 102;
    ELSIF Conflict THEN Fault := 103;
    ELSIF MotionMode AND NOT AllowMotion THEN Fault := 104;
    ELSIF NOT HasHeartbeat OR Vision.Error OR NOT Vision.Ready OR Vision.SessionID <> Session THEN Fault := 105;
    ELSIF Vision.Mode <> 1 AND NOT LinkOK THEN Fault := 106;
    ELSIF MotionMode AND Reply.ResponseZswByte1.3 THEN Fault := 118;
    ELSIF MotionMode AND (Reply.ResponseZswByte2.3 OR Reply.ResponseZswByte2.4) THEN Fault := 107;
    ELSIF MotionMode AND (Reply.ResponseErrorCode <> 0 OR Reply.ResponseMotion.4 OR Reply.ResponseMotion.6
        OR NOT Reply.ResponseMotion.5 OR Reply.ResponseZswByte1.5 OR Reply.ResponseZswByte1.4
        OR Reply.ResponseZswByte2.0 OR Reply.ResponseDrawingState = 1) THEN Fault := 108;
    ELSIF Vision.Mode <> 1 AND NOT (ActualX >= 0 AND ActualX <= 262.65 AND ActualY >= 0 AND ActualY <= 274.35) THEN Fault := 109;
    ELSIF ScanTime.Q THEN Fault := 110;
    ELSIF SearchTime.Q THEN Fault := 111;
    ELSIF AckTime.Q THEN Fault := 112;
    ELSIF MoveTime.Q THEN Fault := 113;
    ELSIF StopTime.Q THEN Fault := 114;
    ELSIF MeasureTime.Q THEN Fault := 115;
    ELSIF CommitTime.Q AND Vision.ResultID = Vision.RequestID THEN Fault := 117;
    ELSIF Vision.Mode <> 1 AND SSW >= 61 AND SSW <= 64 AND (NOT Released OR ABS(ActualX-StableX) > 0.01 OR ABS(ActualY-StableY) > 0.01) THEN Fault := 116;
    END_IF;
END_IF;

IF Fault = 0 THEN
    CASE SSW OF
        0:  // Latch configuration at start
            IF Enable THEN
                Vision.Mode := DB.VisionMode;
                IF DB.TestSingleCorner OR TestSingleCorner THEN Vision.Mode := 5; END_IF;
                MotionMode := Vision.Mode = 3 OR Vision.Mode >= 5;
                Vision.StepMM := DB.ScanStepMM;
                Vision.Tolerance := DB.ScanTolerance;
                Vision.Clockwise := DB.ScanClockwise;
                FixedSpeed := DB.ScanSpeed;
                Session := Vision.SessionID;
                IF Vision.Mode < 1 OR Vision.Mode > 7 OR NOT (Vision.StepMM >= 2 AND Vision.StepMM <= 30
                    AND Vision.Tolerance >= 0.1 AND Vision.Tolerance <= 1.0 AND FixedSpeed >= 100 AND FixedSpeed <= 3000) THEN Fault := 120;
                ELSIF Conflict OR DB.MoveToTargetCmd OR DB.EstopCmd THEN Fault := 103;
                ELSIF MotionMode AND NOT AllowMotion THEN Fault := 104;
                ELSIF MotionMode AND (NOT Released OR Reply.ResponseZswByte1.3) THEN Fault := 118;
                ELSIF NOT Vision.Ready OR Vision.Error OR NOT HasHeartbeat OR Session = 0 THEN Fault := 105;
                ELSIF Vision.Mode = 7 AND NOT (LinkOK AND Reply.ResponseZswByte2.1 AND Reply.ResponseZswByte2.2
                    AND ABS(ActualX) <= 0.02 AND ABS(ActualY) <= 0.02) THEN Fault := 121;
                ELSE
                    // Accepted start only. Keep the event history and all protocol IDs.
                    DB.VisionScanDone := FALSE;
                    DB.VisionScanError := FALSE;
                    Vision.LastError := 0;
                    LastErrorState := 0;

                    // C1X..C4Y are mirrored from this array at the end of the block.
                    Vision.PaperCornersValid := FALSE;
                    Vision.PaperCornerCount := 0;
                    Vision.CornerSaved := FALSE;
                    FOR Index := 1 TO 4 DO
                        Vision.PaperCorners[Index].X := 0.0;
                        Vision.PaperCorners[Index].Y := 0.0;
                    END_FOR;
                    Index := 0;
                    Vision.PaperWidth := 0.0;
                    Vision.PaperHeight := 0.0;
                    Vision.PaperCenterX := 0.0;
                    Vision.PaperCenterY := 0.0;
                    Vision.PaperOrientation := 0.0;

                    Vision.ActiveX := 0.0;
                    Vision.ActiveY := 0.0;
                    Vision.DirX := 0.0;
                    Vision.DirY := 0.0;
                    Vision.SearchIndex := 0;
                    CurrentEdge := 1;
                    CorrectionCount := 0;
                    Moves := 0;
                    Stops := 0;
                    Completions := 0;
                    Acknowledged := FALSE;
                    TargetCmdAck := FALSE;
                    MoveComplete := FALSE;
                    AtPosition := FALSE;
                    StableX := 0.0;
                    StableY := 0.0;
                    SavedFrame := Vision.FrameID;
                    DeltaX := 0.0;
                    DeltaY := 0.0;
                    Distance2 := 0.0;
                    TravelOK := FALSE;
                    ValidDirection := FALSE;
                    CornerOK := FALSE;
                    Turn := 0.0;
                    CX := 0.0;
                    CY := 0.0;

                    // Phase 0 marks startup until Python acknowledges the first reset.
                    Vision.Phase := 0;
                    NextPhase := 2;
                    IF Vision.Mode = 7 THEN NextPhase := 1; END_IF;
                    IF Vision.Mode = 4 OR Vision.Mode = 5 THEN NextPhase := 4; END_IF;
                    SSW := 60;
                    Reason := 'Start, qualify idle feedback';
                END_IF;
            END_IF;

        6:  // Keep the frozen target until two matching completed reports
            IF Fresh THEN
                IF TargetCmdAck THEN Acknowledged := TRUE;
                ELSIF Acknowledged THEN Fault := 122;
                END_IF;
                IF TargetCmdAck AND Reply.ResponseMotion.1 AND Vision.Stationary THEN
                    IF NOT AtPosition THEN Fault := 123;
                    ELSE Completions := Completions + 1;
                    END_IF;
                ELSE Completions := 0;
                END_IF;
                IF Completions >= 2 THEN
                    MoveComplete := TRUE;
                    Stops := 0;
                    Vision.Phase := NextPhase;
                    Reason := 'Target complete, release and confirm idle';
                    SSW := 60;
                END_IF;
            END_IF;

        60: // Wait for release and three independent identical stationary reports
            IF Vision.Mode = 1 THEN
                SSW := 61;
                Reason := 'Diagnostic reset, no motion';
            ELSIF Fresh THEN
                IF NOT Released THEN Stops := 0;
                ELSIF Stops = 0 OR ActualX <> StableX OR ActualY <> StableY THEN
                    Stops := 1;
                    StableX := ActualX;
                    StableY := ActualY;
                ELSE Stops := Stops + 1;
                END_IF;
                IF Stops >= 3 THEN
                    IF MoveComplete AND NOT AtPosition THEN Fault := 123;
                    ELSE SSW := 61; Reason := 'Stationary, settle optics';
                    END_IF;
                END_IF;
            END_IF;

        61:
            IF (Vision.Mode = 1 OR SettleTime.Q) AND NOT Vision.ResetTrackingAck AND Vision.ResultID = 0 THEN
                Vision.RequestID := Vision.RequestID + 1;
                IF Vision.RequestID = 0 THEN Vision.RequestID := 1; END_IF;
                SSW := 62;
                Reason := 'Request new measurement generation';
            END_IF;

        62:
            IF Vision.ResetTrackingAck AND Vision.AckID = Vision.RequestID AND Vision.ResultID = 0 THEN
                IF Vision.Phase = 0 THEN Vision.Phase := NextPhase; END_IF;
                SSW := 63;
                Reason := 'History cleared, release reset';
            END_IF;

        63:
            IF NOT Vision.ResetTrackingAck AND Vision.AckID = Vision.RequestID AND Vision.ResultID = 0 THEN
                SavedFrame := Vision.FrameID;
                IF Vision.Mode = 1 THEN
                    SSW := 11;
                    Reason := 'Diagnostic reset confirmed';
                ELSE
                    SSW := 64;
                    Reason := 'Await committed fresh frame';
                END_IF;
            END_IF;

        64:
            IF SnapValid THEN
                IF Vision.Kind = 6 THEN Fault := 130;
                ELSIF Vision.Kind = 7 THEN Fault := 131;
                ELSIF Vision.Phase = 1 AND Vision.Kind = 8 AND Vision.PaperDetected THEN
                    Vision.Phase := 2;
                    Stops := 0;
                    SSW := 60;
                    Reason := 'Boundary found, remeasure independently';
                ELSIF Vision.Phase = 1 AND Vision.Kind = 1 AND Vision.SearchIndex < 15 THEN
                    Vision.SearchIndex := Vision.SearchIndex + 1;
                    NextPhase := 1;
                    NewTarget := TRUE;
                    Reason := 'Search waypoint';
                ELSIF Vision.Kind = 2 AND Vision.EdgeDetected AND ValidDirection AND TravelOK
                    AND (Vision.Phase = 2 OR Vision.Phase = 3 OR Vision.Phase = 6) THEN
                    Vision.DirX := Vision.TangentX;
                    Vision.DirY := Vision.TangentY;
                    IF Vision.Mode = 2 THEN
                        SSW := 11;
                        Reason := 'Edge confirmed';
                    ELSIF Vision.EdgeCentered AND Distance2 <= 1.5 * 1.5 THEN
                        CorrectionCount := 0;
                        IF Vision.Mode = 3 THEN SSW := 11;
                        ELSE Vision.Phase := 3; Stops := 0; SSW := 60;
                        END_IF;
                        Reason := 'Edge aligned';
                    ELSE
                        NextPhase := 2;
                        CorrectionCount := CorrectionCount + 1;
                        NewTarget := TRUE;
                        Reason := 'Center edge';
                    END_IF;
                ELSIF Vision.Kind = 3 AND Vision.EdgeDetected AND Vision.EdgeCentered AND ValidDirection
                    AND (Vision.Phase = 3 OR Vision.Phase = 6) AND Vision.Mode >= 6
                    AND Distance2 <= (Vision.StepMM + 1.0) * (Vision.StepMM + 1.0)
                    AND DeltaX * Vision.DirX + DeltaY * Vision.DirY > 0.3 THEN
                    Vision.DirX := Vision.TangentX;
                    Vision.DirY := Vision.TangentY;
                    Vision.CornerSaved := FALSE;
                    CorrectionCount := 0;
                    NextPhase := 3;
                    NewTarget := TRUE;
                    Reason := 'Advance along supported edge';
                ELSIF Vision.Kind = 4 AND Vision.CornerDetected AND ValidDirection
                    AND (Vision.Phase = 4 OR (Vision.Mode >= 6 AND (Vision.Phase = 2 OR Vision.Phase = 3 OR Vision.Phase = 6))) THEN
                    Turn := Vision.TangentX * Vision.OutY - Vision.TangentY * Vision.OutX;
                    IF Vision.Clockwise THEN Turn := -Turn; END_IF;
                    Vision.DirX := Vision.TangentX;
                    Vision.DirY := Vision.TangentY;
                    IF Vision.Mode = 4 THEN
                        SSW := 11;
                        Reason := 'Corner confirmed';
                    ELSIF NOT TravelOK OR NOT (Turn > 0.98 AND ABS(Vision.OutX * Vision.OutX + Vision.OutY * Vision.OutY - 1.0) < 0.01) THEN
                        Fault := 132;
                    ELSIF Vision.CornerCentered AND Distance2 <= Vision.Tolerance * Vision.Tolerance THEN
                        // Use the measured residual once. Store in physical pen coordinates.
                        CX := Vision.TargetX - 54.98;
                        CY := Vision.TargetY + 8.68;
                        CornerOK := CX >= 0 AND CX <= 262.65 AND CY >= 0 AND CY <= 274.35 AND Vision.PaperCornerCount < 4;
                        FOR Index := 1 TO Vision.PaperCornerCount DO
                            IF ABS(CX - Vision.PaperCorners[Index].X) < 2 AND ABS(CY - Vision.PaperCorners[Index].Y) < 2 THEN CornerOK := FALSE; END_IF;
                        END_FOR;
                        IF NOT CornerOK THEN Fault := 133;
                        ELSE
                            Vision.PaperCornerCount := Vision.PaperCornerCount + 1;
                            Vision.PaperCorners[Vision.PaperCornerCount].X := CX;
                            Vision.PaperCorners[Vision.PaperCornerCount].Y := CY;
                            Vision.CornerSaved := TRUE;
                            CorrectionCount := 0;
                            Stops := 0;
                            SSW := 60;
                            IF Vision.Mode = 5 OR Vision.Mode = 6 THEN SSW := 11;
                            ELSIF Vision.PaperCornerCount = 4 THEN Vision.Phase := 5;
                            ELSE
                                CurrentEdge := CurrentEdge + 1;
                                Vision.DirX := Vision.OutX;
                                Vision.DirY := Vision.OutY;
                                Vision.Phase := 6;
                            END_IF;
                            Reason := 'Corner saved';
                        END_IF;
                    ELSE
                        NextPhase := 4;
                        CorrectionCount := CorrectionCount + 1;
                        NewTarget := TRUE;
                        Reason := 'Center corner';
                    END_IF;
                ELSIF Vision.Phase = 5 AND Vision.Kind = 5 AND Vision.PaperCornerCount = 4 AND Vision.Mode = 7
                    AND Vision.Width >= 18 AND Vision.Width <= 380 AND Vision.Height >= 18 AND Vision.Height <= 380
                    AND Vision.CenterX >= 0 AND Vision.CenterX <= 262.65 AND Vision.CenterY >= 0 AND Vision.CenterY <= 274.35
                    AND ABS(Vision.Orientation) <= 180 THEN
                    Vision.PaperWidth := Vision.Width;
                    Vision.PaperHeight := Vision.Height;
                    Vision.PaperCenterX := Vision.CenterX;
                    Vision.PaperCenterY := Vision.CenterY;
                    Vision.PaperOrientation := Vision.Orientation;
                    Vision.PaperCornersValid := TRUE;
                    SSW := 11;
                    Reason := 'Validated rectangle';
                ELSE Fault := 134;
                END_IF;

                IF NewTarget THEN
                    IF NOT (MotionMode AND AllowMotion AND Vision.TargetValid AND TravelOK AND Distance2 > 0.0004
                        AND Distance2 <= 125.0 * 125.0 AND Released AND Vision.ResultID = Vision.RequestID) THEN Fault := 135;
                    ELSIF CorrectionCount > 6 THEN Fault := 136;
                    ELSIF Moves >= 180 THEN Fault := 110;
                    ELSE
                        Vision.ActiveX := Vision.TargetX;
                        Vision.ActiveY := Vision.TargetY;
                        Moves := Moves + 1;
                        Acknowledged := FALSE;
                        Completions := 0;
                        MoveComplete := FALSE;
                        SSW := 6;
                    END_IF;
                END_IF;
            END_IF;

        11:
            DB.VisionScanDone := NOT DB.VisionScanError;
            DB.VisionScanCmd := FALSE;
            DB.ScanArmed := FALSE;
            SSW := 0;
            Reason := 'End, release ownership';
    ELSE Fault := 140;
    END_CASE;
END_IF;

IF Fault <> 0 THEN
    Vision.LastError := Fault;
    LastErrorState := BeforeState;
    DB.VisionScanDone := FALSE;
    DB.VisionScanError := TRUE;
    IF BeforeState <> 0 THEN Vision.PaperCornersValid := FALSE; END_IF;
    IF MotionMode OR Conflict THEN DB.StopCmd := TRUE; END_IF;
    DB.ScanArmed := FALSE;
    SSW := 11;
    Reason := CONCAT('Abort ', INT_TO_STRING(Fault));
END_IF;

MoveRequest := SSW = 6;
Vision.Enable := SSW <> 0 AND SSW <> 11;
Vision.ResetTracking := SSW = 62;
Vision.DetectEdge := SSW = 64 AND Vision.Phase <> 5;
Vision.DetectCorner := Vision.DetectEdge AND Vision.Mode >= 4;
Vision.C1X := Vision.PaperCorners[1].X;
Vision.C1Y := Vision.PaperCorners[1].Y;
Vision.C2X := Vision.PaperCorners[2].X;
Vision.C2Y := Vision.PaperCorners[2].Y;
Vision.C3X := Vision.PaperCorners[3].X;
Vision.C3Y := Vision.PaperCorners[3].Y;
Vision.C4X := Vision.PaperCorners[4].X;
Vision.C4Y := Vision.PaperCorners[4].Y;
IF SSW <> BeforeState THEN
    PreviousState := BeforeState;
    TransitionReason := Reason;
    EventHead := (EventHead + 1) MOD 64;
    EventCycle[EventHead] := Cycle;
    EventFrom[EventHead] := BeforeState;
    EventTo[EventHead] := SSW;
    EventError[EventHead] := Fault;
    EventReason[EventHead] := Reason;
    EventRequest[EventHead] := Vision.RequestID;
    EventActual[EventHead].X := ActualX;
    EventActual[EventHead].Y := ActualY;
    EventTarget[EventHead].X := Vision.ActiveX;
    EventTarget[EventHead].Y := Vision.ActiveY;
    EventAck[EventHead] := TargetCmdAck;
    EventComplete[EventHead] := MoveComplete;
END_IF;
DB.VisionScanStep := SSW;
Vision.State := SSW;