TYPE ESP_Zsw :
	
STRUCT
    RdyForRcvNewPnt 	: BOOL := FALSE;
    RdyForEn        	: BOOL := FALSE;
    Enabled         	: BOOL := FALSE;
    Off1            	: BOOL := FALSE;
    Off2            	: BOOL := FALSE;
    PenDn           	: BOOL := FALSE;
    RdyStartNewDrw  	: BOOL := FALSE;
    RdyContPrevDrw  	: BOOL := FALSE;
    DrwProccAct     	: BOOL := FALSE;
    SnsrHomeX       	: BOOL := FALSE;
    SnsrHomeY       	: BOOL := FALSE;
    SnsrLimitX      	: BOOL := FALSE;
    SnsrLimitY      	: BOOL := FALSE;
    MovingAuto      	: BOOL := FALSE;
    MovingHome      	: BOOL := FALSE;
    MovingManual    	: BOOL := FALSE;
END_STRUCT

END_TYPE