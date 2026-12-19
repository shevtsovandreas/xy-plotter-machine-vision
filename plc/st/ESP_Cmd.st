TYPE ESP_Cmd :
	
STRUCT
    Stw                    : UINT := 0;   // ESP32 control word
    PointFlags             : UINT := 0;   // Point command flags
    ContourNum             : UINT := 0;   // Contour number
    PointNum               : UINT := 0;   // Point number
    Speed                  : UINT := 0;   // Movement speed
    Coord_X                : UINT := 0;   // Target X coordinate
    Coord_Y                : UINT := 0;   // Target Y coordinate
	
    ManMoveSpeed           : UINT := 0;   // Manual movement speed
	
    TargetX                : UINT := 0;   // Target X coordinate
    TargetY                : UINT := 0;   // Target Y coordinate
    TargetMoveSpeed        : UINT := 0;   // Target movement speed
		
    Magic                  : UINT;
    Sequence               : UINT;
    TargetID               : UINT;
    CRC                    : UINT;
END_STRUCT

END_TYPE