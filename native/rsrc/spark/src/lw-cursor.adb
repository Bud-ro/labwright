
package body Lw.Cursor is

   procedure Put (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U8; Ok : in out Boolean) is
   begin
      if Ok and then Pos < Limit then
         Target (Pos) := Value;
         Pos := Pos + 1;
      else
         Ok := False;
      end if;
   end Put;

   procedure Put16 (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U16; Ok : in out Boolean) is
   begin
      if Ok and then Pos <= Limit - Be16_Size then
         Put_Be16 (Target, Pos, Value);
         Pos := Pos + Be16_Size;
      else
         Ok := False;
      end if;
   end Put16;

   procedure Put32 (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U32; Ok : in out Boolean) is
   begin
      if Ok and then Pos <= Limit - Be32_Size then
         Put_Be32 (Target, Pos, Value);
         Pos := Pos + Be32_Size;
      else
         Ok := False;
      end if;
   end Put32;

   procedure Put_Bytes
     (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Source : Byte_Array; From : Big; Count : Big; Ok : in out Boolean)
   is
   begin
      if Ok and then Fits (Source'Length, From, Count) and then Count <= Limit - Pos then
         Copy (Source, From, Target, Pos, Count);
         Pos := Pos + Count;
      else
         Ok := False;
      end if;
   end Put_Bytes;

   procedure Put_Earlier (Target : in out Byte_Array; Pos : in out Big; Limit : Big; From : Big; Count : Big; Ok : in out Boolean)
   is
   begin
      if Ok and then From >= 0 and then Count >= 0 and then From <= Pos - Count and then Count <= Limit - Pos then
         for I in 0 .. Count - 1 loop
            Target (Pos + I) := Target (From + I);
            pragma Loop_Invariant (for all J in 0 .. I => Target (Pos + J) = Target (From + J));
            pragma Loop_Invariant
              (for all J in Target'Range =>
                 (if J < Pos or else J > Pos + I then Target (J) = Target'Loop_Entry (J)));
         end loop;
         Pos := Pos + Count;
      else
         Ok := False;
      end if;
   end Put_Earlier;

   procedure Put_Zeros (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Count : Big; Ok : in out Boolean) is
   begin
      if Ok and then Count >= 0 and then Count <= Limit - Pos then
         Zero (Target, Pos, Count);
         Pos := Pos + Count;
      else
         Ok := False;
      end if;
   end Put_Zeros;

end Lw.Cursor;
