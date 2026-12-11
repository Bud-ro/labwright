with Lw.Rows; use Lw.Rows;

package Lw.Spans with
  Pure,
  Always_Terminates
is

   function Is_Space (B : U8) return Boolean is (B in 16#20# | 16#09# .. 16#0d#);

   function Lower (B : U8) return U8;

   function Same_Run (Pool : Byte_Array; A : Length; B : Length; Len : Length; Fold : Boolean) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, A, Len) and then Fits (Pool'Length, B, Len);

   function Same_Bytes (Pool : Byte_Array; A : Span; B : Span; Fold : Boolean) return Boolean with
     Pre => Fits (Pool'Length, Big (A.First), Big (A.Len)) and then Fits (Pool'Length, Big (B.First), Big (B.Len));

   function Span_Is (Pool : Byte_Array; First : Length; Len : Length; Text : String; Fold : Boolean) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len) and then Text'First = 1 and then Text'Last < Natural'Last;

   function Within (Pool : Byte_Array; S : Span) return Span with
     Post => Fits (Pool'Length, Big (Within'Result.First), Big (Within'Result.Len));

   function Trimmed (Pool : Byte_Array; S : Span) return Span with
     Pre  => Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len)),
     Post => Fits (Pool'Length, Big (Trimmed'Result.First), Big (Trimmed'Result.Len));

end Lw.Spans;
