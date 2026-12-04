package Lw.Sorting with
  Pure,
  Always_Terminates
is

   function Valid (Order : Words; Count : Big) return Boolean is
     (for all I in Order'Range => Big (Order (I)) < Count);

   function Before (Key : Keys; Left : U32; Right : U32) return Boolean is
     (Key (Big (Left)) < Key (Big (Right)) or else (Key (Big (Left)) = Key (Big (Right)) and then Left < Right))
   with Pre => Big (Left) < Key'Length and then Big (Right) < Key'Length;

   procedure Sort (Order : in out Words; Key : Keys) with
     Pre  => Valid (Order, Key'Length),
     Post => Valid (Order, Key'Length);

end Lw.Sorting;
