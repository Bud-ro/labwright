with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Determined with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Join (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; N : Big; M : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then N in 0 .. 2 * U32_Last and then M in 0 .. 2 * U32_Last
       and then Fits (B1'Length, A1, N + M)
       and then Fits (B2'Length, A2, N + M) and then Same (B1, A1, B2, A2, N)
       and then Same (B1, A1 + N, B2, A2 + N, M),
     Post => Same (B1, A1, B2, A2, N + M);

   procedure Pops_Determined
     (Records : Record_Array; First : Big; J : Big; K : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   with
     Pre  => Records'First = 0 and then B1'First = 0 and then B2'First = 0 and then Row_Ok (Records, First, J)
       and then A1 in 0 .. B1'Length and then A2 in 0 .. B2'Length
       and then A1 + Pair_Len * (J - First + 1) <= 3 * Cap and then A2 + Pair_Len * (J - First + 1) <= 3 * Cap
       and then Pops_Encode (Records, First, J, K, B1, A1) and then Pops_Encode (Records, First, J, K, B2, A2),
     Post => Fits (B1'Length, A1, Pops_Len (Records, First, J, K))
       and then Fits (B2'Length, A2, Pops_Len (Records, First, J, K))
       and then Same (B1, A1, B2, A2, Pops_Len (Records, First, J, K)),
     Subprogram_Variant => (Decreases => J);

   procedure Upto_Determined
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B1 : Byte_Array; Base1 : Big;
      B2 : Byte_Array; Base2 : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B1'First = 0
       and then B2'First = 0 and then First >= 0 and then I in First .. Records'Length and then Base1 in 0 .. U32_Last
       and then Base2 in 0 .. U32_Last and then Before (Records, First, Items, I) <= U32_Last
       and then Base1 + Before (Records, First, Items, I) <= B1'Length
       and then Base2 + Before (Records, First, Items, I) <= B2'Length
       and then Upto (Records, First, Items, Pool, I, B1, Base1)
       and then Upto (Records, First, Items, Pool, I, B2, Base2),
     Post => Same (B1, Base1 + Length_Word, B2, Base2 + Length_Word, Before (Records, First, Items, I) - Length_Word),
     Subprogram_Variant => (Decreases => I);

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
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B1'First = 0
       and then B2'First = 0
       and then Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B1, Base1, Len1)
       and then Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B2, Base2, Len2),
     Post => Len1 = Len2 and then Same (B1, Base1, B2, Base2, Len1);

end Lw.Heap_Determined;
