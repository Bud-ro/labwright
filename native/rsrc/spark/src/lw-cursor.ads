with Lw.Octets; use Lw.Octets;

package Lw.Cursor with
  Pure,
  Always_Terminates
is

   function Kept (Before : Byte_Array; After : Byte_Array; From : Big; To : Big) return Boolean is
     (Before'First = 0 and then After'First = 0 and then Before'Length = After'Length
      and then (for all I in After'Range => (if I < From or else I >= To then After (I) = Before (I))))
   with Ghost;

   function Wrote (Before : Byte_Array; After : Byte_Array; Was_Ok : Boolean; Ok : Boolean; Start : Big; Pos : Big; Count : Big)
     return Boolean
   is
     (Before'First = 0 and then After'First = 0 and then Pos >= 0
      and then (if Ok then
           Was_Ok and then Start in 0 .. U32_Last and then Count in 0 .. U32_Last and then Pos = Start + Count
           and then Pos <= After'Length and then Kept (Before, After, Start, Pos)))
   with Ghost;

   procedure Put (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U8; Ok : in out Boolean) with
     Inline,
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, 1)
       and then (if Ok then Target (Pos'Old) = Value) and then (if Ok'Old and then Pos'Old < Limit then Ok);

   procedure Put16 (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U16; Ok : in out Boolean) with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Be16_Size)
       and then (if Ok then Fits (Target'Length, Pos'Old, Be16_Size) and then Be16 (Target, Pos'Old) = Value
                   and then Target (Pos'Old) = High_Byte (Value) and then Target (Pos'Old + 1) = Low_Byte (Value))
       and then (if Ok'Old and then Pos'Old <= Limit - Be16_Size then Ok);

   procedure Put32 (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U32; Ok : in out Boolean) with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Be32_Size)
       and then (if Ok then Fits (Target'Length, Pos'Old, Be32_Size) and then Be32 (Target, Pos'Old) = Value
                   and then Target (Pos'Old) = Byte_Of (Value, 3 * Byte_Bits)
                   and then Target (Pos'Old + 1) = Byte_Of (Value, 2 * Byte_Bits)
                   and then Target (Pos'Old + 2) = Byte_Of (Value, Byte_Bits)
                   and then Target (Pos'Old + 3) = Byte_Of (Value, 0))
       and then (if Ok'Old and then Pos'Old <= Limit - Be32_Size then Ok);

   procedure Put_Bytes
     (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Source : Byte_Array; From : Big; Count : Big; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Source'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Count)
       and then (if Ok then Fits (Source'Length, From, Count) and then Fits (Target'Length, Pos'Old, Count)
                   and then Same (Target, Pos'Old, Source, From, Count))
       and then (if Ok'Old and then Fits (Source'Length, From, Count) and then Count <= Limit - Pos'Old then Ok);

   procedure Put_Earlier (Target : in out Byte_Array; Pos : in out Big; Limit : Big; From : Big; Count : Big; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Count)
       and then (if Ok then From >= 0 and then From <= Pos'Old - Count and then Fits (Target'Length, Pos'Old, Count)
                   and then Same (Target, Pos'Old, Target, From, Count));

   procedure Put_Zeros (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Count : Big; Ok : in out Boolean) with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Count)
       and then (if Ok then Fits (Target'Length, Pos'Old, Count) and then All_Zero (Target, Pos'Old, Count));

end Lw.Cursor;
