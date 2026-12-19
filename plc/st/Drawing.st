{attribute 'qualified_only'}
VAR_GLOBAL
	
	TotalNumbContours 	: UINT := 0;                    	// Total number of contours
    TotalNumbPoints   	: UINT := 0;                    	// Total number of points

    Contour 			: ARRAY[0..700] OF PLC_Contour;     // Contour data array
    Points  			: ARRAY[0..7000] OF PLC_Point;      // Point data array

END_VAR