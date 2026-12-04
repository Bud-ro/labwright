with Lw.Octets; use Lw.Octets;

package body Lw.Cursor is

   procedure Put (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U8; Ok : in out Boolean) is
   begin
      if Ok and then Pos < Limit then
         Target (Pos) := Value;
         Pos := Pos + 1;
      else
         Ok := False;
      end if;
   end Put;

   procedure Put16 (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U16; Ok : in out Boolean) is
   begin
      Put (Target, Pos, Limit, High_Byte (Value), Ok);
      Put (Target, Pos, Limit, Low_Byte (Value), Ok);
   end Put16;

   procedure Put32 (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U32; Ok : in out Boolean) is
   begin
      Put (Target, Pos, Limit, Byte_Of (Value, 3 * Byte_Bits), Ok);
      Put (Target, Pos, Limit, Byte_Of (Value, 2 * Byte_Bits), Ok);
      Put (Target, Pos, Limit, Byte_Of (Value, Byte_Bits), Ok);
      Put (Target, Pos, Limit, Byte_Of (Value, 0), Ok);
   end Put32;

   procedure Put_Bytes
     (Target : in out Bytes; Pos : in out Big; Limit : Big; Source : Bytes; From : Big; Count : Big; Ok : in out Boolean)
   is
   begin
      if Ok and then Fits (Source'Length, From, Count) and then Count <= Limit - Pos then
         Copy (Source, From, Target, Pos, Count);
         Pos := Pos + Count;
      else
         Ok := False;
      end if;
   end Put_Bytes;

   procedure Put_Earlier (Target : in out Bytes; Pos : in out Big; Limit : Big; From : Big; Count : Big; Ok : in out Boolean)
   is
   begin
      if Ok and then From >= 0 and then Count >= 0 and then From <= Pos - Count and then Count <= Limit - Pos then
         for I in 0 .. Count - 1 loop
            Target (Pos + I) := Target (From + I);
         end loop;
         Pos := Pos + Count;
      else
         Ok := False;
      end if;
   end Put_Earlier;

   procedure Put_Zeros (Target : in out Bytes; Pos : in out Big; Limit : Big; Count : Big; Ok : in out Boolean) is
   begin
      if Ok and then Count >= 0 and then Count <= Limit - Pos then
         Zero (Target, Pos, Count);
         Pos := Pos + Count;
      else
         Ok := False;
      end if;
   end Put_Zeros;

end Lw.Cursor;
