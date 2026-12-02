package Lw.Octets with
  Pure,
  Always_Terminates
is

   Be16_Size : constant := 2;
   Be32_Size : constant := 4;
   Max_Pascal_Length : constant := 16#ff#;

   function Fits (B : Bytes; At_Offset : Offset; Count : Offset) return Boolean is
     (Count <= B'Length and then At_Offset <= B'Length - Count);

   function Unchanged_Outside (Before : Bytes; After : Bytes; At_Offset : Offset; Count : Offset) return Boolean is
     (Before'Length = After'Length
      and then
        (for all I in After'Range => (if I < At_Offset or else I - At_Offset >= Count then After (I) = Before (I))))
   with Ghost;

end Lw.Octets;
