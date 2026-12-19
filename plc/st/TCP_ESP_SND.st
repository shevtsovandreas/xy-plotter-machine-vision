TYPE TCP_ESP_SND :
	
STRUCT
    CommandStw             : UINT := 0;   // ESP32 control word
    CommandPointFlags      : UINT := 0;   // Point command flags
    CommandContourNum      : UINT := 0;   // Contour number
    CommandPointNum        : UINT := 0;   // Point number
    CommandSpeed           : UINT := 0;   // Movement speed
    CommandCoord_X         : UINT := 0;   // Target X coordinate
    CommandCoord_Y         : UINT := 0;   // Target Y coordinate
    CommandManMoveSpeed    : UINT := 0;   // Manual movement speed
    CommandTargetX         : UINT := 0;   // Target X coordinate
    CommandTargetY         : UINT := 0;   // Target Y coordinate
    CommandTargetMoveSpeed : UINT := 0;   // Target movement speed
    CommandMagic           : UINT;
    CommandSequence        : UINT;
    CommandTargetID        : UINT;
    CommandCRC             : UINT;
END_STRUCT

END_TYPE