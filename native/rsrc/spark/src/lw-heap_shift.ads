with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;   use Lw.Heap_Spec;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Shift with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Part (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; Len : Big; Offset : Big; N : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, A1, Len) and then Fits (B2'Length, A2, Len)
       and then Offset in 0 .. Len
       and then N in 0 .. Len - Offset and then Same (B1, A1, B2, A2, Len),
     Post => Fits (B1'Length, A1 + Offset, N) and then Fits (B2'Length, A2 + Offset, N)
       and then Same (B1, A1 + Offset, B2, A2 + Offset, N);

   procedure Length_Shift
     (Has_Length : Boolean; Length_Dev : Span; Pool : Byte_Array; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; Len : Big)
   with
     Pre  => Pool'First = 0 and then B1'First = 0 and then B2'First = 0 and then A1 >= 0 and then A2 >= 0
       and then Len >= Length_Word
       and then Length_Encodes (Has_Length, Length_Dev, Pool, B1, A1, Len)
       and then Fits (B2'Length, A2, Length_Word) and then Same (B1, A1, B2, A2, Length_Word),
     Post => Length_Encodes (Has_Length, Length_Dev, Pool, B2, A2, Len);

   procedure Items_Shift
     (Items : Item_Array; First : Big; Count : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   with
     Pre  => Items'First = 0 and then B1'First = 0 and then B2'First = 0 and then First >= 0
       and then Count in 0 .. Max_Items and then First + Count <= Items'Length
       and then A1 in 0 .. 2 * U32_Last and then A2 in 0 .. 2 * U32_Last
       and then Fits (B1'Length, A1, Items_Size (Items, First, Count))
       and then Fits (B2'Length, A2, Items_Size (Items, First, Count))
       and then Same (B1, A1, B2, A2, Items_Size (Items, First, Count))
       and then Items_Encode (Items, First, Count, B1, A1),
     Post => Items_Encode (Items, First, Count, B2, A2),
     Subprogram_Variant => (Decreases => Count);

   procedure Encodes_Shift
     (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   with
     Pre  => Items'First = 0 and then Pool'First = 0 and then B1'First = 0 and then B2'First = 0
       and then Encodes (Rec, Items, Pool, B1, A1) and then A2 in 0 .. U32_Last
       and then Fits (B2'Length, A2, Size_Of (Rec, Items))
       and then Fits (B1'Length, A1, Size_Of (Rec, Items))
       and then Same (B1, A1, B2, A2, Size_Of (Rec, Items)),
     Post => Encodes (Rec, Items, Pool, B2, A2);

   procedure Pops_Shift
     (Records : Record_Array; First : Big; J : Big; K : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   with
     Pre  => Records'First = 0 and then B1'First = 0 and then B2'First = 0 and then Row_Ok (Records, First, J)
       and then A1 >= 0 and then A2 >= 0
       and then A1 + Pair_Len * (J - First + 1) <= 3 * Cap and then A2 + Pair_Len * (J - First + 1) <= 3 * Cap
       and then Pops_Encode (Records, First, J, K, B1, A1)
       and then Fits (B1'Length, A1, Pops_Len (Records, First, J, K))
       and then Fits (B2'Length, A2, Pops_Len (Records, First, J, K))
       and then Same (B1, A1, B2, A2, Pops_Len (Records, First, J, K)),
     Post => Pops_Encode (Records, First, J, K, B2, A2),
     Subprogram_Variant => (Decreases => J);

   procedure Upto_Shift
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B1 : Byte_Array; Base1 : Big;
      B2      : Byte_Array; Base2 : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B1'First = 0
       and then B2'First = 0 and then First >= 0 and then I in First .. Records'Length and then Base1 in 0 .. U32_Last
       and then Base2 in 0 .. U32_Last
       and then Upto (Records, First, Items, Pool, I, B1, Base1)
       and then Base1 + Before (Records, First, Items, I) <= B1'Length
       and then Base2 + Before (Records, First, Items, I) <= B2'Length
       and then Same (B1, Base1, B2, Base2, Before (Records, First, Items, I)),
     Post => Upto (Records, First, Items, Pool, I, B2, Base2),
     Subprogram_Variant => (Decreases => I);

   procedure Heap_Shift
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
      B2         : Byte_Array;
      Base2      : Big;
      Len        : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B1'First = 0
       and then B2'First = 0
       and then Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B1, Base1, Len)
       and then Base2 in 0 .. U32_Last and then Fits (B2'Length, Base2, Len)
       and then Same (B1, Base1, B2, Base2, Len),
     Post => Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B2, Base2, Len);

end Lw.Heap_Shift;
