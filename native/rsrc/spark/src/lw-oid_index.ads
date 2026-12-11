with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Sorting;    use Lw.Sorting;

package Lw.Oid_Index with
  Pure,
  Always_Terminates
is

   function Ready (Key : U64_Array; Order : U32_Array; Count : Big) return Boolean is
     (Key'First = 0 and then Order'First = 0 and then Count <= Key'Length and then Valid (Order, Count));

   procedure Build
     (Objects : Object_Row_Array; Count : Big; Key : in out U64_Array; Order, Spare : in out U32_Array)
   with
     Pre  => Key'First = 0 and then Order'First = 0 and then Spare'First = 0 and then Objects'First = 0
       and then Count in 0 .. Objects'Length and then Count <= Key'Length and then Count <= Order'Length
       and then Count <= Spare'Length,
     Post => Ready (Key, Order, Count);

   function Find (Key : U64_Array; Order : U32_Array; Count : Big; Oid : U32) return U32 with
     Pre  => Key'First = 0 and then Order'First = 0 and then Ready (Key, Order, Count),
     Post => Find'Result = None or else Big (Find'Result) < Count;

end Lw.Oid_Index;
