TYPE TCP_Rcv :

STRUCT
    Req    		: BOOL;
	Ndr    		: BOOL;
    Done   		: BOOL;
    Busy   		: BOOL;
    Error  		: BOOL;
	ErrorID		: NBS.ERROR;
    Status		: WORD;
	Len			: UDINT;
END_STRUCT

END_TYPE