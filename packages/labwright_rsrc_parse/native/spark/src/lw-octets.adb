with System;

package body Lw.Octets is

   use type System.Bit_Order;

   pragma Compile_Time_Error
     (System.Default_Bit_Order /= System.Low_Order_First, "the host order words are written low byte first");

   function Be16 (B : Bytes; At_Offset : Position) return U16 is
     (Shift_Left (U16 (B (At_Offset)), U8_Bits) or U16 (B (At_Offset + 1)));

   function Be32 (B : Bytes; At_Offset : Position) return U32 is
     (Shift_Left (U32 (B (At_Offset)), 3 * U8_Bits)
      or Shift_Left (U32 (B (At_Offset + 1)), 2 * U8_Bits)
      or Shift_Left (U32 (B (At_Offset + 2)), U8_Bits)
      or U32 (B (At_Offset + 3)));

   function Be64 (B : Bytes; At_Offset : Position) return U64 is
     (Shift_Left (U64 (Be32 (B, At_Offset)), U32'Size) or U64 (Be32 (B, At_Offset + Be32_Size)));

   function Word (B : Bytes; At_Offset : Position) return Offset is (Offset (Be32 (B, At_Offset)));

   procedure Put_Be32 (B : in out Bytes; At_Offset : Position; Value : U32) is
   begin
      B (At_Offset) := U8 (Shift_Right (Value, 3 * U8_Bits));
      B (At_Offset + 1) := U8 (Shift_Right (Value, 2 * U8_Bits) and U32 (U8'Last));
      B (At_Offset + 2) := U8 (Shift_Right (Value, U8_Bits) and U32 (U8'Last));
      B (At_Offset + 3) := U8 (Value and U32 (U8'Last));
   end Put_Be32;

   procedure Same_Word_Same_Bytes (Source : Bytes; From : Position; Target : Bytes; To : Position) is
   begin
      null;
   end Same_Word_Same_Bytes;

   procedure Same_Bytes_Same_Word (Source : Bytes; From : Position; Target : Bytes; To : Position) is
   begin
      pragma Assert (Target (To) = Source (From));
      pragma Assert (Target (To + 1) = Source (From + 1));
      pragma Assert (Target (To + 2) = Source (From + 2));
      pragma Assert (Target (To + 3) = Source (From + 3));
   end Same_Bytes_Same_Word;

   function Host_U16 (B : Bytes; At_Offset : Position) return U16 is
     (Shift_Left (U16 (B (At_Offset + 1)), U8_Bits) or U16 (B (At_Offset)));

   function Host_U32 (B : Bytes; At_Offset : Position) return U32 is
     (Shift_Left (U32 (B (At_Offset + 3)), 3 * U8_Bits)
      or Shift_Left (U32 (B (At_Offset + 2)), 2 * U8_Bits)
      or Shift_Left (U32 (B (At_Offset + 1)), U8_Bits)
      or U32 (B (At_Offset)));

   procedure Same_Bytes_Same_Host_U32 (Source : Bytes; From : Position; Target : Bytes; To : Position) is
   begin
      pragma Assert (Target (To) = Source (From));
      pragma Assert (Target (To + 1) = Source (From + 1));
      pragma Assert (Target (To + 2) = Source (From + 2));
      pragma Assert (Target (To + 3) = Source (From + 3));
   end Same_Bytes_Same_Host_U32;

   function Host_U64 (B : Bytes; At_Offset : Position) return U64 is
     (Shift_Left (U64 (Host_U32 (B, At_Offset + U32_Size)), U32'Size) or U64 (Host_U32 (B, At_Offset)));

   procedure Put_Host_U16 (B : in out Bytes; At_Offset : Position; Value : U16) is
   begin
      B (At_Offset) := U8 (Value and U16 (U8'Last));
      B (At_Offset + 1) := U8 (Shift_Right (Value, U8_Bits));
   end Put_Host_U16;

   procedure Put_Host_U32 (B : in out Bytes; At_Offset : Position; Value : U32) is
   begin
      B (At_Offset) := U8 (Value and U32 (U8'Last));
      B (At_Offset + 1) := U8 (Shift_Right (Value, U8_Bits) and U32 (U8'Last));
      B (At_Offset + 2) := U8 (Shift_Right (Value, 2 * U8_Bits) and U32 (U8'Last));
      B (At_Offset + 3) := U8 (Shift_Right (Value, 3 * U8_Bits));
   end Put_Host_U32;

   procedure Put_Host_U64 (B : in out Bytes; At_Offset : Position; Value : U64) is
   begin
      Put_Host_U32 (B, At_Offset, U32 (Value and U64 (U32'Last)));
      Put_Host_U32 (B, At_Offset + U32_Size, U32 (Shift_Right (Value, U32'Size)));
   end Put_Host_U64;

   function All_Printable (B : Bytes; At_Offset : Offset; Count : Offset) return Boolean is
   begin
      for I in At_Offset .. At_Offset + Count - 1 loop
         if not Is_Printable (B (I)) then
            return False;
         end if;
      end loop;
      return True;
   end All_Printable;

   function Count_Printable (B : Bytes; At_Offset : Offset; Count : Offset) return Offset is
      Printable : Offset := 0;
   begin
      for I in At_Offset .. At_Offset + Count - 1 loop
         pragma Loop_Invariant (Printable <= I - At_Offset);
         if Is_Printable (B (I)) then
            Printable := Printable + 1;
         end if;
      end loop;
      return Printable;
   end Count_Printable;

   function Trailing_Pascal_Start (B : Bytes; From : Offset; To : Offset) return Optional_Offset is
      Extent  : constant Offset := To - From;
      Longest : Offset;
      Start   : Offset;
   begin
      if Extent < 2 then
         return None;
      end if;
      Longest := Offset'Min (Extent - 1, Max_Pascal_Length);
      for Length in reverse 1 .. Longest loop
         Start := To - 1 - Length;
         if Offset (B (Start)) = Length and then All_Printable (B, Start + 1, Length) then
            return Start;
         end if;
      end loop;
      return None;
   end Trailing_Pascal_Start;

   procedure Copy (Source : Bytes; From : Offset; Target : in out Bytes; To : Offset; Count : Offset) is
   begin
      if Count > 0 then
         Target (To .. To + Count - 1) := Source (From .. From + Count - 1);
      end if;
   end Copy;

   procedure Fill_Zero (Target : in out Bytes; To : Offset; Count : Offset) is
   begin
      if Count > 0 then
         Target (To .. To + Count - 1) := [others => 0];
      end if;
   end Fill_Zero;

end Lw.Octets;
