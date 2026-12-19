TYPE TCP_Snd :

STRUCT
    Req    		: BOOL;
    Done   		: BOOL;
    Busy   		: BOOL;
    Error  		: BOOL;
	ErrorID		: NBS.ERROR;
    Status		: WORD;
	Len			: UDINT;
END_STRUCT

END_TYPE