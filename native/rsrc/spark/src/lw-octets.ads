package Lw.Octets with
  Pure,
  Always_Terminates
is

   Be16_Size : constant := 2;
   Be32_Size : constant := 4;
   Byte_Bits : constant := 8;

   function Be16 (B : Byte_Array; At_Offset : Index) return U16 is
     (U16 (B (At_Offset)) * U8_Modulus + U16 (B (At_Offset + 1)))
   with Pre => B'First = 0 and then Fits (B'Length, At_Offset, Be16_Size);

   function Be32 (B : Byte_Array; At_Offset : Index) return U32 is
     (U32 (B (At_Offset)) * U16_Modulus * U8_Modulus
      + U32 (B (At_Offset + 1)) * U16_Modulus
      + U32 (B (At_Offset + 2)) * U8_Modulus
      + U32 (B (At_Offset + 3)))
   with Pre => B'First = 0 and then Fits (B'Length, At_Offset, Be32_Size);

   function High_Byte (Value : U16) return U8 is (U8 (Value / U8_Modulus));

   function Low_Byte (Value : U16) return U8 is (U8 (Value mod U8_Modulus));

   function Byte_Of (Value : U32; Shift : Natural) return U8 is
     (U8 ((Value / 2 ** Shift) mod U8_Modulus))
   with Pre => Shift < 32;

   procedure Put_Be16 (B : in out Byte_Array; At_Offset : Index; Value : U16) with
     Pre  => B'First = 0 and then Fits (B'Length, At_Offset, Be16_Size),
     Post => Be16 (B, At_Offset) = Value
       and then B (At_Offset) = High_Byte (Value) and then B (At_Offset + 1) = Low_Byte (Value)
       and then (for all I in B'Range => (if I < At_Offset or else I >= At_Offset + Be16_Size then B (I) = B'Old (I)));

   procedure Put_Be32 (B : in out Byte_Array; At_Offset : Index; Value : U32) with
     Pre  => B'First = 0 and then Fits (B'Length, At_Offset, Be32_Size),
     Post => Be32 (B, At_Offset) = Value
       and then B (At_Offset) = Byte_Of (Value, 3 * Byte_Bits) and then B (At_Offset + 1) = Byte_Of (Value, 2 * Byte_Bits)
       and then B (At_Offset + 2) = Byte_Of (Value, Byte_Bits) and then B (At_Offset + 3) = Byte_Of (Value, 0)
       and then (for all I in B'Range => (if I < At_Offset or else I >= At_Offset + Be32_Size then B (I) = B'Old (I)));

   function Same (Left : Byte_Array; Left_At : Big; Right : Byte_Array; Right_At : Big; Count : Big) return Boolean is
     (Left'First = 0 and then Right'First = 0
       and then (for all I in 0 .. Count - 1 => Left (Left_At + I) = Right (Right_At + I)))
   with Pre => Fits (Left'Length, Left_At, Count) and then Fits (Right'Length, Right_At, Count);

   function All_Zero (B : Byte_Array; At_Offset : Big; Count : Big) return Boolean is
     (B'First = 0 and then (for all I in 0 .. Count - 1 => B (At_Offset + I) = 0))
   with Pre => Fits (B'Length, At_Offset, Count);

   procedure Copy (Source : Byte_Array; From : Big; Target : in out Byte_Array; To : Big; Count : Big) with
     Pre  => Source'First = 0 and then Target'First = 0 and then Fits (Source'Length, From, Count)
       and then Fits (Target'Length, To, Count),
     Post => Same (Source, From, Target, To, Count)
       and then (for all I in Target'Range => (if I < To or else I >= To + Count then Target (I) = Target'Old (I)));

   procedure Zero (Target : in out Byte_Array; To : Big; Count : Big) with
     Pre  => Target'First = 0 and then Fits (Target'Length, To, Count),
     Post => All_Zero (Target, To, Count)
       and then (for all I in Target'Range => (if I < To or else I >= To + Count then Target (I) = Target'Old (I)));

end Lw.Octets;
