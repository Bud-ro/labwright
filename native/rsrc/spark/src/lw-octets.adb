package body Lw.Octets is

   procedure Put_Be16 (B : in out Byte_Array; At_Offset : Index; Value : U16) is
   begin
      B (At_Offset) := High_Byte (Value);
      B (At_Offset + 1) := Low_Byte (Value);
   end Put_Be16;

   procedure Put_Be32 (B : in out Byte_Array; At_Offset : Index; Value : U32) is
   begin
      B (At_Offset) := Byte_Of (Value, 3 * Byte_Bits);
      B (At_Offset + 1) := Byte_Of (Value, 2 * Byte_Bits);
      B (At_Offset + 2) := Byte_Of (Value, Byte_Bits);
      B (At_Offset + 3) := Byte_Of (Value, 0);
   end Put_Be32;

   procedure Copy (Source : Byte_Array; From : Big; Target : in out Byte_Array; To : Big; Count : Big) is
   begin
      if Count > 0 then
         Target (To .. To + Count - 1) := Source (From .. From + Count - 1);
      end if;
   end Copy;

   procedure Zero (Target : in out Byte_Array; To : Big; Count : Big) is
   begin
      if Count > 0 then
         Target (To .. To + Count - 1) := [others => 0];
      end if;
   end Zero;

end Lw.Octets;
