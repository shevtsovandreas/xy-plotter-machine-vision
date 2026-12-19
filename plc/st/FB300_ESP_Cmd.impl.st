SAVE_TIMER(IN := SSW > 1, PT := T#5S, Q => SAVE_T.Q);

// Reset state machine when disabled
IF NOT Enable OR NOT TCP_Conn_Estab THEN
    TargetCmdAck := FALSE;
    SSW := 0;
    PrevNumExpected := 0;
END_IF;

RtrigConnLost(CLK := ConnLost);

IF RtrigConnLost.Q THEN
    SSW := 0;
END_IF;

CASE SSW OF

    0:   // Initial state
        RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1 := 0;
        RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2 := 0;
        EspZsw.RdyForRcvNewPnt := FALSE;
        SND_ESP_Buffer.TCP_ESP_SND := SND_ESP_Buffer.Default;

        IF Enable AND TCP_Conn_Estab THEN
            CurrContForSend := 1;
            PrevNumExpected := 0;
            SSW := 3;
        END_IF;

    1:   // Check whether the ESP is ready to receive a new point
        IF EspZsw.RdyForRcvNewPnt AND NOT ScanOwner AND PointsTotalNum > 0 THEN
            CurrNumExpected := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseNumExpected;

            // Reset contour number when ESP requests the first point of a new drawing
            IF CurrNumExpected = 1 THEN
                CurrContForSend := 1;
            END_IF;

            // ESP requests the first point or the next sequential point
            IF (CurrNumExpected = 1 OR CurrNumExpected = PrevNumExpected + 1) AND CurrNumExpected <= PointsTotalNum AND CurrNumExpected <= 7000 AND ContourTotalNum <= 700 THEN
                SSW := 2;

                // Switch to the next contour when the requested point is outside the current contour range
                WHILE CurrNumExpected > Drawing.Contour[CurrContForSend].StartIndex + Drawing.Contour[CurrContForSend].PointCount - 1 AND CurrContForSend < Drawing.TotalNumbContours DO
                    CurrContForSend := CurrContForSend + 1;
                END_WHILE;

            // ESP received the last point
            ELSIF CurrNumExpected - 1 = PointsTotalNum THEN
                SSW := 3;

            // ESP is still requesting the previously sent point
            ELSE
                SSW := 3;
            END_IF;
        ELSE
            // Send dummy values while still updating the control word.
            SND_ESP_Buffer.TCP_ESP_SND.CommandPointNum := 9999;
            SND_ESP_Buffer.TCP_ESP_SND.CommandSpeed := 9999;
            SND_ESP_Buffer.TCP_ESP_SND.CommandCoord_X := 9999;
            SND_ESP_Buffer.TCP_ESP_SND.CommandCoord_Y := 9999;
            AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags, BitNumber := 0, State := FALSE);   // Clear bit 0
            AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags, BitNumber := 1, State := FALSE);   // Clear bit 1
            AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags, BitNumber := 2, State := FALSE);   // Clear bit 2
            SSW := 3;
        END_IF;

    2:   // Prepare point data in the send buffer

        // Point data
        SND_ESP_Buffer.TCP_ESP_SND.CommandPointNum := CurrNumExpected;
        SND_ESP_Buffer.TCP_ESP_SND.CommandSpeed := Drawing.Points[CurrNumExpected].Speed;
        SND_ESP_Buffer.TCP_ESP_SND.CommandCoord_X := Drawing.Points[CurrNumExpected].Coord_X;
        SND_ESP_Buffer.TCP_ESP_SND.CommandCoord_Y := Drawing.Points[CurrNumExpected].Coord_Y;

        // Detect the first and last point of the current contour
        IsFirstPointOfContour :=
            CurrNumExpected = Drawing.Contour[CurrContForSend].StartIndex;

        IsLastPointOfContour :=
            CurrNumExpected =
            Drawing.Contour[CurrContForSend].StartIndex
            + Drawing.Contour[CurrContForSend].PointCount - 1;

        SND_ESP_Buffer.TCP_ESP_SND.CommandContourNum := CurrContForSend;

        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags, BitNumber := 0, State := IsLastPointOfContour);
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags, BitNumber := 1, State := Drawing.Points[CurrNumExpected].CmdType <> 2);

        // Check whether this is the final point of the entire drawing
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags, BitNumber := 2, State := CurrNumExpected = PointsTotalNum);

        IF Drawing.Points[CurrNumExpected].CmdType = 2 THEN
            DebugPointNum := CurrNumExpected;
            DebugFirstPoint := IsFirstPointOfContour;
            DebugPointFlags := SND_ESP_Buffer.TCP_ESP_SND.CommandPointFlags;
        END_IF;

        IF DB.CleanCmd THEN
            SND_ESP_Buffer.TCP_ESP_SND := SND_ESP_Buffer.Default;
        END_IF;

        SSW := 3;

    3:   // Prepare the control word

        SND_ESP_Buffer.TCP_ESP_SND.CommandManMoveSpeed := INT_TO_UINT(DB.ManMoveSpeed);
        SND_ESP_Buffer.TCP_ESP_SND.CommandTargetMoveSpeed := INT_TO_UINT(DB.TargetMoveSpeed);
        SND_ESP_Buffer.TCP_ESP_SND.CommandTargetX := REAL_TO_UINT(DB.TargetX * 100.0);
        SND_ESP_Buffer.TCP_ESP_SND.CommandTargetY := REAL_TO_UINT(DB.TargetY * 100.0);

        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 0,  State := NOT DB.StopCmd);   // stop off1
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 1,  State := NOT DB.EstopCmd);   // estop off2
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 2,  State := DB.AutoCmd);   // auto or manual move by hmi
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 3,  State := DB.MoveCmd);   // move enable
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 4,  State := DB.HomeCmd);   // home
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 5,  State := DB.CleanCmd);   // clean buffer
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 6,  State := DB.ManualPenDn);   // manual mode: pen down
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 7,  State := DB.ManMoveEast OR DB.ManMoveNEast OR DB.ManMoveSEast);   // manual mode: X positive
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 8,  State := DB.ManMoveWest OR DB.ManMoveNWest OR DB.ManMoveSWest);   // manual mode: X negative
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 9,  State := DB.ManMoveNorth OR DB.ManMoveNEast OR DB.ManMoveNWest);   // manual mode: Y positive
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 10, State := DB.ManMoveSouth OR DB.ManMoveSEast OR DB.ManMoveSWest);   // manual mode: Y negative
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 11, State := DB.MoveToTargetCmd);   // target mode: start
        AssignBit(Value := SND_ESP_Buffer.TCP_ESP_SND.CommandStw, BitNumber := 12, State := DB.TargetPenDn);   // target mode: pen down

        // Isolate scan from jog, drawing, homing and HMI target writes.
        IF ScanOwner THEN
            SND_ESP_Buffer.TCP_ESP_SND.CommandStw := SND_ESP_Buffer.TCP_ESP_SND.CommandStw AND UINT#16#000B;
            IF ScanMove AND DB.MoveCmd AND NOT DB.StopCmd AND NOT DB.EstopCmd THEN
                SND_ESP_Buffer.TCP_ESP_SND.CommandTargetX := REAL_TO_UINT(Vision.ActiveX * 100.0);
                SND_ESP_Buffer.TCP_ESP_SND.CommandTargetY := REAL_TO_UINT(Vision.ActiveY * 100.0);
                SND_ESP_Buffer.TCP_ESP_SND.CommandTargetMoveSpeed := INT_TO_UINT(FixedSpeed);
                SND_ESP_Buffer.TCP_ESP_SND.CommandStw := SND_ESP_Buffer.TCP_ESP_SND.CommandStw OR UINT#16#2800;
            END_IF;
            SND_ESP_Buffer.TCP_ESP_SND.CommandPointNum := 9999;
        END_IF;
        TxSeq := TxSeq + 1;
        SND_ESP_Buffer.TCP_ESP_SND.CommandMagic := UINT#16#5636;
        SND_ESP_Buffer.TCP_ESP_SND.CommandSequence := TxSeq;
        SND_ESP_Buffer.TCP_ESP_SND.CommandTargetID := TargetID;
        pBytes := ADR(SND_ESP_Buffer.TCP_ESP_SND);
        CrcWord := WORD#16#FFFF;
        FOR iByte := 0 TO 27 DO
            CrcWord := CrcWord XOR BYTE_TO_WORD(pBytes[iByte]);
            FOR iBit := 1 TO 8 DO
                IF CrcWord.0 THEN
                    CrcWord := SHR(CrcWord, 1) XOR WORD#16#A001;
                ELSE
                    CrcWord := SHR(CrcWord, 1);
                END_IF;
            END_FOR;
        END_FOR;
        SND_ESP_Buffer.TCP_ESP_SND.CommandCRC := WORD_TO_UINT(CrcWord);
        // Continue with transmission when the TCP connection is established
        IF TCP_Conn_Estab THEN
            SSW := 4;
        ELSE
            SSW := 1;
        END_IF;

    4:   // Send point and control data
        IF TCP_Snd_Done THEN
            SSW := 5;

            // Store the last successfully sent point number
            IF EspZsw.RdyForRcvNewPnt AND SND_ESP_Buffer.TCP_ESP_SND.CommandPointNum <> 9999 THEN
                PrevNumExpected := SND_ESP_Buffer.TCP_ESP_SND.CommandPointNum;
            END_IF;
        END_IF;

    5:   // Wait for ESP response containing the next expected point number
        IF TCP_Rcv_Ndr THEN

            TargetCmdAck := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseMotion.%X0
                AND RCV_ESP_Buffer.TCP_ESP_RCV.ResponseTargetID = TargetID;

            // Detect an unexpected jump in the requested point number
            IF RCV_ESP_Buffer.TCP_ESP_RCV.ResponseNumExpected > CurrNumExpected + 1 THEN
                ErrPointNum := ErrPointNum + 1;
            END_IF;

            NewContDone := UINT_TO_INT(RCV_ESP_Buffer.TCP_ESP_RCV.ResponseLastContDone);
            NewContRcvd := UINT_TO_INT(RCV_ESP_Buffer.TCP_ESP_RCV.ResponseLastContRcv);
            SSW := 6;
        // FB200 closes a timed-out stream. Never retry a stale send buffer.
        END_IF;

    6:   // Update ESP status word
        EspZsw.RdyForRcvNewPnt := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X0;   // ready for rcv new point
        EspZsw.RdyForEn := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X1;   // ready for switching on
        EspZsw.Enabled := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X2;   // enabled
        EspZsw.Off1 := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X3;   // off1
        EspZsw.Off2 := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X4;   // off2
        EspZsw.PenDn := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X5;   // pen down
        EspZsw.RdyContPrevDrw := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X6;   // ready to continue drw
        EspZsw.RdyStartNewDrw := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte1.%X7;   // ready to start new drw
        EspZsw.DrwProccAct := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X0;   // drw in process
        EspZsw.SnsrHomeX := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X1;   // sensor home x
        EspZsw.SnsrHomeY := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X2;   // sensor home y
        EspZsw.SnsrLimitX := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X3;   // sensor limit x
        EspZsw.SnsrLimitY := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X4;   // sensor limit y
        EspZsw.MovingAuto := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X5;   // auto move
        EspZsw.MovingHome := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X6;   // homing move
        EspZsw.MovingManual := RCV_ESP_Buffer.TCP_ESP_RCV.ResponseZswByte2.%X7;   // manual move
        SSW := 7;

    7:   // Update contour status flags
        IF NewContDone > PrevContDone THEN   // Mark newly completed contours as done
            FOR i_cntr := PrevContDone + 1 TO NewContDone DO
                Drawing.Contour[i_cntr].Done := TRUE;

                // Periodically save the last completed point number
                IF i_cntr = NewContDone AND SAVE_T.Q THEN
                    SavedPointNum := Drawing.Contour[i_cntr].StartIndex + Drawing.Contour[i_cntr].PointCount;
                END_IF;
            END_FOR;
        END_IF;

        // Mark newly received contours as received by the ESP
        IF NewContRcvd > PrevContRcvd THEN
            FOR i_cntr := PrevContRcvd + 1 TO NewContRcvd DO
                Drawing.Contour[i_cntr].RcvdByEsp := TRUE;
            END_FOR;
        END_IF;

        // Convert the current ESP coordinates to engineering units
        CurrCoordEsp.X := UINT_TO_REAL(RCV_ESP_Buffer.TCP_ESP_RCV.ResponseCoord_X) / 100;
        CurrCoordEsp.Y := UINT_TO_REAL(RCV_ESP_Buffer.TCP_ESP_RCV.ResponseCoord_Y) / 100;

        // Store contour status for comparison during the next cycle
        PrevContDone := NewContDone;
        PrevContRcvd := NewContRcvd;

        SSW := 1;

END_CASE;

// Generate TCP send and receive requests
TCP_Snd_Req := SSW = 4;
TCP_Rcv_Req := SSW = 5;
SnsrHomeX := EspZsw.SnsrHomeX;
SnsrHomeY := EspZsw.SnsrHomeY;
SnsrLimitX := EspZsw.SnsrLimitX;
SnsrLimitY := EspZsw.SnsrLimitY;