package Lw.Cells.Writer with
  Pure,
  Always_Terminates
is

   function Measure (S : Store; I : Position) return Offset with
     Pre                => Linked (S) and then I in S'Range,
     Post               => Measure'Result = Size (S, I),
     Subprogram_Variant => (Decreases => I);

   procedure Put (S : Store; Pool : Bytes; I : Position; B : in out Bytes; At_Offset : Offset) with
     Pre                =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Size (S, I) < Max_Offset
       and then Octets.Fits (B, At_Offset, Size (S, I)),
     Post               =>
       Encodes (S, Pool, I, B, At_Offset) and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Size (S, I)),
     Subprogram_Variant => (Decreases => I);

   procedure Put_Word (B : in out Bytes; At_Offset : Offset; Value : U32) with
     Pre  => Octets.Fits (B, At_Offset, Width (Be32_Word)),
     Post => Word_Image (Value, B, At_Offset) and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Width (Be32_Word));

   procedure Put_Zeros (B : in out Bytes; From : Offset; To : Offset) with
     Pre  => From <= To and then To <= B'Length,
     Post => Zeros (B, From, To) and then Octets.Unchanged_Outside (B'Old, B, From, To - From);

end Lw.Cells.Writer;
