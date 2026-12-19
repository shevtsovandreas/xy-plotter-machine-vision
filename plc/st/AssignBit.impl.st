IF State THEN
    Value := Value OR SHL(WORD#1, BitNumber);
ELSE
    Value := Value AND NOT SHL(WORD#1, BitNumber);
END_IF;