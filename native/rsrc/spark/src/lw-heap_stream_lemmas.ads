with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;   use Lw.Heap_Spec;
with Lw.Heap_Stream; use Lw.Heap_Stream;
with Lw.Cursor;      use Lw.Cursor;

package Lw.Heap_Stream_Lemmas with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Same_Part (B1 : Byte_Array; B2 : Byte_Array; Base : Big; Len : Big; Offset : Big; N : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, Base, Len)
       and then Fits (B2'Length, Base, Len)
       and then Offset in 0 .. Len and then N in 0 .. Len - Offset
       and then Same (B1, Base, B2, Base, Len),
     Post => Fits (B1'Length, Base + Offset, N) and then Fits (B2'Length, Base + Offset, N)
       and then Same (B1, Base + Offset, B2, Base + Offset, N);

   procedure Length_Bytes
     (Has_Length : Boolean; Length_Dev : Span; Pool : Byte_Array; B1 : Byte_Array; B2 : Byte_Array; Base : Big; Len : Big)
   with
     Pre  => Pool'First = 0 and then B1'First = 0 and then B2'First = 0 and then Base >= 0 and then Len >= Length_Word
       and then Length_Encodes (Has_Length, Length_Dev, Pool, B1, Base, Len)
       and then Fits (B2'Length, Base, Length_Word) and then Same (B1, Base, B2, Base, Length_Word),
     Post => Length_Encodes (Has_Length, Length_Dev, Pool, B2, Base, Len);

   procedure Kept_Same (Before : Byte_Array; After : Byte_Array; From : Big; To : Big; Lo : Big; N : Big) with
     Pre  => Before'First = 0 and then After'First = 0 and then Kept (Before, After, From, To)
       and then Fits (Before'Length, Lo, N) and then Lo + N <= From,
     Post => Fits (After'Length, Lo, N) and then Same (Before, Lo, After, Lo, N);

   procedure Kept_Join (B1 : Byte_Array; B2 : Byte_Array; B3 : Byte_Array; From : Big; Mid : Big; To : Big) with
     Pre  => B1'First = 0 and then B3'First = 0 and then From <= Mid and then Mid <= To
       and then Kept (B1, B2, From, Mid) and then Kept (B2, B3, Mid, To),
     Post => Kept (B1, B3, From, To);

   procedure Items_Bytes (Items : Item_Array; First : Big; Count : Big; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big) with
     Pre  => Items'First = 0 and then B1'First = 0 and then B2'First = 0 and then First >= 0
       and then Count in 0 .. Max_Items and then First + Count <= Items'Length
       and then At_Offset in 0 .. 2 * U32_Last
       and then Fits (B1'Length, At_Offset, Items_Size (Items, First, Count))
       and then Fits (B2'Length, At_Offset, Items_Size (Items, First, Count))
       and then Same (B1, At_Offset, B2, At_Offset, Items_Size (Items, First, Count))
       and then Items_Encode (Items, First, Count, B1, At_Offset),
     Post => Items_Encode (Items, First, Count, B2, At_Offset),
     Subprogram_Variant => (Decreases => Count);

   procedure Encodes_Bytes (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   with
     Pre  => Items'First = 0 and then Pool'First = 0 and then B1'First = 0 and then B2'First = 0
       and then Encodes (Rec, Items, Pool, B1, At_Offset)
       and then Fits (B2'Length, At_Offset, Size_Of (Rec, Items))
       and then Fits (B1'Length, At_Offset, Size_Of (Rec, Items))
       and then Same (B1, At_Offset, B2, At_Offset, Size_Of (Rec, Items)),
     Post => Encodes (Rec, Items, Pool, B2, At_Offset);

   procedure Encodes_Fits (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B : Byte_Array; At_Offset : Big) with
     Pre  => Items'First = 0 and then B'First = 0 and then Encodes (Rec, Items, Pool, B, At_Offset),
     Post => Size_Of (Rec, Items) = Size (Rec, Items) and then Fits (B'Length, At_Offset, Size_Of (Rec, Items));

   procedure Pops_Bytes
     (Records : Record_Array; First : Big; J : Big; K : Big; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   with
     Pre  => Records'First = 0 and then B1'First = 0 and then B2'First = 0 and then Row_Ok (Records, First, J)
       and then At_Offset >= 0
       and then At_Offset + Pair_Len * (J - First + 1) <= 3 * Cap
       and then Pops_Encode (Records, First, J, K, B1, At_Offset)
       and then Fits (B1'Length, At_Offset, Pops_Len (Records, First, J, K))
       and then Fits (B2'Length, At_Offset, Pops_Len (Records, First, J, K))
       and then Same (B1, At_Offset, B2, At_Offset, Pops_Len (Records, First, J, K)),
     Post => Pops_Encode (Records, First, J, K, B2, At_Offset),
     Subprogram_Variant => (Decreases => J);

   procedure Upto_Bytes
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B1 : Byte_Array; B2 : Byte_Array;
      Base : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B1'First = 0
       and then B2'First = 0 and then First >= 0 and then I in First .. Records'Length and then Base in 0 .. U32_Last
       and then Upto (Records, First, Items, Pool, I, B1, Base)
       and then Base + Before (Records, First, Items, I) <= B1'Length
       and then Base + Before (Records, First, Items, I) <= B2'Length
       and then Same (B1, Base, B2, Base, Before (Records, First, Items, I)),
     Post => Upto (Records, First, Items, Pool, I, B2, Base),
     Subprogram_Variant => (Decreases => I);

end Lw.Heap_Stream_Lemmas;
