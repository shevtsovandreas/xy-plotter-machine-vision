TYPE PLC_Point :
	
STRUCT
    CmdType : UINT := 0;     // Point command type
    Speed   : UINT := 0;     // Movement speed
    Coord_X : UINT := 0;     // Target X coordinate
    Coord_Y : UINT := 0;     // Target Y coordinate
END_STRUCT

END_TYPE