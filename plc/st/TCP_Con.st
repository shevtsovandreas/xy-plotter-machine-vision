TYPE TCP_Con :

STRUCT
    Req    		: BOOL;
    Done   		: BOOL;
    Busy   		: BOOL;
    Error  		: BOOL;
	ErrorID		: NBS.ERROR;
    Active		: BOOL;
	ConnBusy    : BOOL;
	ConnError   : BOOL;
	ConnErrorID : NBS.ERROR;
	Connected   : BOOL;
END_STRUCT

END_TYPE