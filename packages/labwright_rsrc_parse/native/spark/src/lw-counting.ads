generic
   type Row is private;
   type Row_Array is array (Position range <>) of Row;
   with function Owner (R : Row) return U32;
package Lw.Counting with
  Pure,
  Ghost,
  Always_Terminates
is

   function Countable (Rows : Row_Array; Upto : Offset) return Boolean is
     (Rows'First = 0 and then Rows'Length <= U32_Last and then Upto <= Rows'Length);

   function Owner_At (Rows : Row_Array; At_Row : Offset) return Offset is (Offset (Owner (Rows (At_Row)))) with
     Pre => At_Row in Rows'Range;

   function Count (Rows : Row_Array; Of_Owner : Offset; Upto : Offset) return Offset is
     (if Upto = 0
      then 0
      else Count (Rows, Of_Owner, Upto - 1) + (if Owner_At (Rows, Upto - 1) = Of_Owner then 1 else 0))
   with Pre => Countable (Rows, Upto), Post => Count'Result <= Upto, Subprogram_Variant => (Decreases => Upto);

   function Below (Rows : Row_Array; Owners : Offset; Upto : Offset) return Offset is
     (if Upto = 0
      then 0
      else Below (Rows, Owners, Upto - 1) + (if Owner_At (Rows, Upto - 1) < Owners then 1 else 0))
   with Pre => Countable (Rows, Upto), Post => Below'Result <= Upto, Subprogram_Variant => (Decreases => Upto);

   procedure Below_None (Rows : Row_Array; Upto : Offset) with
     Pre                => Countable (Rows, Upto),
     Post               => Below (Rows, 0, Upto) = 0,
     Subprogram_Variant => (Decreases => Upto);

   procedure Below_All (Rows : Row_Array; Owners : Offset; Upto : Offset) with
     Pre                => Countable (Rows, Upto) and then (for all R in 0 .. Upto - 1 => Owner_At (Rows, R) < Owners),
     Post               => Below (Rows, Owners, Upto) = Upto,
     Subprogram_Variant => (Decreases => Upto);

   procedure Below_Step (Rows : Row_Array; Owners : Offset; Upto : Offset) with
     Pre                => Countable (Rows, Upto) and then Owners <= U32_Last,
     Post               => Below (Rows, Owners + 1, Upto) = Below (Rows, Owners, Upto) + Count (Rows, Owners, Upto),
     Subprogram_Variant => (Decreases => Upto);

   procedure Below_Orders (Rows : Row_Array; Fewer : Offset; More : Offset; Upto : Offset) with
     Pre                => Countable (Rows, Upto) and then Fewer <= More,
     Post               => Below (Rows, Fewer, Upto) <= Below (Rows, More, Upto),
     Subprogram_Variant => (Decreases => Upto);

   procedure Count_Grows (Rows : Row_Array; Of_Owner : Offset; Earlier : Offset; Later : Offset) with
     Pre                => Countable (Rows, Later) and then Earlier <= Later,
     Post               => Count (Rows, Of_Owner, Earlier) <= Count (Rows, Of_Owner, Later),
     Subprogram_Variant => (Decreases => Later);

   procedure Count_Steps (Rows : Row_Array; Owners : Offset; At_Row : Offset) with
     Pre  => Countable (Rows, At_Row) and then At_Row < Rows'Length,
     Post =>
       (for all O in 0 .. Owners - 1 =>
          Count (Rows, O, At_Row + 1) = Count (Rows, O, At_Row) + (if O = Owner_At (Rows, At_Row) then 1 else 0));

end Lw.Counting;
