package Lw.Cursor with
  Pure,
  Always_Terminates
is

   procedure Put (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U8; Ok : in out Boolean) with
     Inline,
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0;

   procedure Put16 (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U16; Ok : in out Boolean) with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0;

   procedure Put32 (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U32; Ok : in out Boolean) with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0;

   procedure Put_Bytes
     (Target : in out Bytes; Pos : in out Big; Limit : Big; Source : Bytes; From : Big; Count : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0;

   procedure Put_Earlier (Target : in out Bytes; Pos : in out Big; Limit : Big; From : Big; Count : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0;

   procedure Put_Zeros (Target : in out Bytes; Pos : in out Big; Limit : Big; Count : Big; Ok : in out Boolean) with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0;

end Lw.Cursor;
