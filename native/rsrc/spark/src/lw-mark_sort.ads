with Lw.Rows; use Lw.Rows;

package Lw.Mark_Sort with
  Pure,
  Always_Terminates
is

   function Before (Left : Extent_Row; Right : Extent_Row) return Boolean is
     (Left.Start < Right.Start
      or else (Left.Start = Right.Start
               and then (Left.Len > Right.Len
                         or else (Left.Len = Right.Len
                                  and then (Left.Table < Right.Table
                                            or else (Left.Table = Right.Table and then Left.Row < Right.Row))))));

   procedure Sort (Marks : in out Extent_Table; Spare : in out Extent_Table; Count : Length) with
     Pre => Count <= Marks'Length and then Count <= Spare'Length;

end Lw.Mark_Sort;
