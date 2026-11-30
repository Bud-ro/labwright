package Lw.Octets with
  Pure,
  Always_Terminates
is

   Be16_Size : constant := 2;
   Be32_Size : constant := 4;
   U16_Size : constant := 2;
   U32_Size : constant := 4;
   U64_Size : constant := 8;

   Printable_First : constant U8 := 16#20#;
   Printable_End : constant U8 := 16#7f#;
   Max_Pascal_Length : constant := 16#ff#;

   function Fits (B : Bytes; At_Offset : Offset; Count : Offset) return Boolean is
     (Count <= B'Length and then At_Offset <= B'Length - Count);

   function Be16 (B : Bytes; At_Offset : Position) return U16 with
     Pre => Fits (B, At_Offset, Be16_Size);

   function Be32 (B : Bytes; At_Offset : Position) return U32 with
     Pre => Fits (B, At_Offset, Be32_Size);

   function Word (B : Bytes; At_Offset : Position) return Offset with
     Pre  => Fits (B, At_Offset, Be32_Size),
     Post => Word'Result <= U32_Last;

   procedure Put_Be32 (B : in out Bytes; At_Offset : Position; Value : U32) with
     Pre => Fits (B, At_Offset, Be32_Size);

   function Host_U32 (B : Bytes; At_Offset : Position) return U32 with
     Pre => Fits (B, At_Offset, U32_Size);

   function Host_U64 (B : Bytes; At_Offset : Position) return U64 with
     Pre => Fits (B, At_Offset, U64_Size);

   procedure Put_Host_U16 (B : in out Bytes; At_Offset : Position; Value : U16) with
     Pre => Fits (B, At_Offset, U16_Size);

   procedure Put_Host_U32 (B : in out Bytes; At_Offset : Position; Value : U32) with
     Pre => Fits (B, At_Offset, U32_Size);

   procedure Put_Host_U64 (B : in out Bytes; At_Offset : Position; Value : U64) with
     Pre => Fits (B, At_Offset, U64_Size);

   function Is_Printable (Value : U8) return Boolean is
     (Value >= Printable_First and then Value < Printable_End);

   function All_Printable (B : Bytes; At_Offset : Offset; Count : Offset) return Boolean with
     Pre => Fits (B, At_Offset, Count);

   function Trailing_Pascal_Start (B : Bytes; From : Offset; To : Offset) return Optional_Offset with
     Pre  => From <= To and then To <= B'Length,
     Post =>
       Trailing_Pascal_Start'Result = None
       or else
         (Trailing_Pascal_Start'Result >= From
          and then Trailing_Pascal_Start'Result < To - 1
          and then Offset (B (Trailing_Pascal_Start'Result)) = To - 1 - Trailing_Pascal_Start'Result);

   procedure Copy (Source : Bytes; From : Offset; Target : in out Bytes; To : Offset; Count : Offset) with
     Pre => Fits (Source, From, Count) and then Fits (Target, To, Count);

   procedure Fill_Zero (Target : in out Bytes; To : Offset; Count : Offset) with
     Pre => Fits (Target, To, Count);

end Lw.Octets;
