with Lw.Rows; use Lw.Rows;

package Lw.Mark_Sort with
  Pure,
  Always_Terminates
is

   function Field_Rank (Field : U16) return U32 is (if Field = No_Field then 0 else U32 (Field) + 1);

   function Same_Kind (Left : Extent_Row; Right : Extent_Row) return Boolean is
     (Left.Field = Right.Field or else (Left.Field /= No_Field and then Right.Field /= No_Field));

   function Before (Left : Extent_Row; Right : Extent_Row) return Boolean is
     (Left.Start < Right.Start
      or else (Left.Start = Right.Start
               and then (Left.Len > Right.Len
                         or else (Left.Len = Right.Len
                                  and then (if not Same_Kind (Left, Right) then Field_Rank (Left.Field) < Field_Rank (Right.Field)
                                            else Left.Table < Right.Table
                                              or else (Left.Table = Right.Table
                                                       and then (Left.Row < Right.Row
                                                                 or else (Left.Row = Right.Row
                                                                          and then Field_Rank (Left.Field)
                                                                                     < Field_Rank (Right.Field)))))))));

   procedure Sort (Marks : in out Extent_Array; Spare : in out Extent_Array; Count : Length) with
     Pre => Marks'First = 0 and then Spare'First = 0 and then Count <= Marks'Length and then Count <= Spare'Length;

end Lw.Mark_Sort;
