TYPE PLC_Contour :

STRUCT
    RcvdByEsp    : BOOL := FALSE;   // Contour received by ESP32
    Done         : BOOL := FALSE;   // Contour drawing completed
    StartIndex   : UINT := 0;       // Start index of contour in point buffer
    PointCount   : UINT := 0;       // Number of points in contour
    CurrentPoint : UINT := 0;       // Current point number
END_STRUCT

END_TYPE