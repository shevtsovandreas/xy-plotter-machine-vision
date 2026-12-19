TYPE TMR :

STRUCT
	IN : BOOL := FALSE;      // Timer enable input
    PT : TIME := T#0MS;      // Preset time
    Q  : BOOL := FALSE;      // Timer output
END_STRUCT

END_TYPE