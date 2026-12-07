with Lw.Heap_Spec;   use Lw.Heap_Spec;
with Lw.Heap_Lemmas; use Lw.Heap_Lemmas;

package body Lw.Heap_Determined is

   procedure Join (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; N : Big; M : Big) is
   begin
      pragma Assert (for all K in 0 .. N + M - 1 => (if K >= N then B1 (A1 + N + (K - N)) = B2 (A2 + N + (K - N))));
   end Join;

   procedure Pops_Determined
     (Records : Record_Array; First : Big; J : Big; K : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   is
      X : Big;
   begin
      if J < First or else Live (Records (J), K) then
         return;
      end if;
      X := Up (Records, First, J);
      if Closes (Records (J)) then
         Pops_Determined (Records, First, X, K, B1, A1 + Pair_Len, B2, A2 + Pair_Len);
         pragma Assert (B1 (A1) = B2 (A2) and then B1 (A1 + 1) = B2 (A2 + 1));
         pragma Assert (Same (B1, A1, B2, A2, Pair_Len));
         Join (B1, A1, B2, A2, Pair_Len, Pops_Len (Records, First, X, K));
      else
         Pops_Determined (Records, First, X, K, B1, A1, B2, A2);
      end if;
   end Pops_Determined;

   procedure Upto_Determined
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B1 : Byte_Array; Base1 : Big;
      B2 : Byte_Array; Base2 : Big)
   is
      Prior  : Big;
      Pops   : Big;
      At_Rec : Big;
      Rec    : Record_Row;
   begin
      if I <= First then
         return;
      end if;
      Prior := Before (Records, First, Items, I - 1);
      Pops := Pops_Len (Records, First, I - 2, I - 1);
      At_Rec := Rec_At (Records, First, Items, I - 1);
      Rec := Records (I - 1);
      pragma Assert (At_Rec = Prior + Pops);
      pragma Assert (Before (Records, First, Items, I) = At_Rec + Size_Of (Rec, Items));
      Upto_Determined (Records, First, Items, Pool, I - 1, B1, Base1, B2, Base2);
      Pops_Determined (Records, First, I - 2, I - 1, B1, Base1 + Prior, B2, Base2 + Prior);
      Record_Determined (Rec, Items, Pool, B1, Base1 + At_Rec, B2, Base2 + At_Rec);
      pragma Assert (Size_Of (Rec, Items) = Size (Rec, Items));
      Join (B1, Base1 + Length_Word, B2, Base2 + Length_Word, Prior - Length_Word, Pops);
      Join (B1, Base1 + Length_Word, B2, Base2 + Length_Word, At_Rec - Length_Word, Size (Rec, Items));
   end Upto_Determined;

   procedure Heap_Determined
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B1         : Byte_Array;
      Base1      : Big;
      Len1       : Big;
      B2         : Byte_Array;
      Base2      : Big;
      Len2       : Big)
   is
      pragma Unreferenced (Length_Dev, Len1, Len2);
      Body_End : constant Big := Before (Records, First, Items, Last);
      Tail_At1 : constant Big := Tail_At (Records, First, Items, Last);
      N        : constant Big := Big (Tail.Len);
   begin
      pragma Assert (Tail_At1 = Body_End + Pops_Len (Records, First, Last - 1, Last));
      Upto_Determined (Records, First, Items, Pool, Last, B1, Base1, B2, Base2);
      Pops_Determined (Records, First, Last - 1, Last, B1, Base1 + Body_End, B2, Base2 + Body_End);
      if Has_Length then
         pragma Assert (for all X in Big range 0 .. Length_Word - 1 => B1 (Base1 + X) = B2 (Base2 + X));
      else
         Be32_Determined (B1, Base1, B2, Base2);
      end if;
      pragma Assert (Same (B1, Base1, B2, Base2, Length_Word));
      pragma Assert (for all X in 0 .. N - 1 => B1 (Base1 + Tail_At1 + X) = B2 (Base2 + Tail_At1 + X));
      Join (B1, Base1, B2, Base2, Length_Word, Body_End - Length_Word);
      Join (B1, Base1, B2, Base2, Body_End, Tail_At1 - Body_End);
      Join (B1, Base1, B2, Base2, Tail_At1, N);
   end Heap_Determined;

end Lw.Heap_Determined;
