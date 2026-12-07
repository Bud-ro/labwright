with Lw.Rows; use Lw.Rows;

package Lw.Spans with
  Pure,
  Always_Terminates
is

   function Is_Space (B : U8) return Boolean is (B in 16#20# | 16#09# .. 16#0d#);

   function Trimmed (Pool : Byte_Array; S : Span) return Span with
     Pre  => Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len)),
     Post => Fits (Pool'Length, Big (Trimmed'Result.First), Big (Trimmed'Result.Len));

end Lw.Spans;
