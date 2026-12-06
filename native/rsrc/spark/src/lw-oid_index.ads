with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Sorting;    use Lw.Sorting;

package Lw.Oid_Index with
  Pure,
  Always_Terminates
is

   function Ready (Key : Keys; Order : Words; Count : Big) return Boolean is
     (Count <= Key'Length and then Valid (Order, Count));

   procedure Build (Objects : Object_Row_Array; Count : Big; Key : in out Keys; Order : in out Words) with
     Pre  => Objects'First = 0 and then Count in 0 .. Objects'Length and then Count <= Key'Length
       and then Count <= Order'Length,
     Post => Ready (Key, Order, Count);

   function Find (Key : Keys; Order : Words; Count : Big; Oid : U32) return U32 with
     Pre  => Ready (Key, Order, Count),
     Post => Find'Result = None or else Big (Find'Result) < Count;

end Lw.Oid_Index;
