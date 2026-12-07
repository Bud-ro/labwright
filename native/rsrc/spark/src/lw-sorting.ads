with Lw.Rows; use Lw.Rows;
with Lw.Mark_Sort;

package Lw.Sorting with
  Pure,
  Always_Terminates
is

   function Valid (Order : U32_Array; Count : Big) return Boolean is
     (Order'First = 0 and then Count in 0 .. Order'Length
       and then (for all I in 0 .. Count - 1 => Big (Order (I)) < Count));

   function Before (Key : U64_Array; Left : U32; Right : U32) return Boolean is
     (Key'First = 0 and then (Key (Big (Left)) < Key (Big (Right)) or else (Key (Big (Left)) = Key (Big (Right))
       and then Left < Right)))
   with Pre => Big (Left) < Key'Length and then Big (Right) < Key'Length;

   procedure Sort (Order : in out U32_Array; Key : U64_Array; Count : Big) with
     Pre  => Order'First = 0 and then Key'First = 0 and then Count in 0 .. Order'Length and then Count <= Key'Length,
     Post => Valid (Order, Count);

   function Before (Left : Extent_Row; Right : Extent_Row) return Boolean is (Lw.Mark_Sort.Before (Left, Right));

   procedure Sort_Extents (Marks : in out Extent_Array; Count : Big) with
     Pre => Marks'First = 0 and then Count in 0 .. Marks'Length;

end Lw.Sorting;
