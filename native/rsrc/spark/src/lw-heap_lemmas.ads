with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;   use Lw.Heap_Spec;

package Lw.Heap_Lemmas with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Be16_Determined (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, A1, Be16_Size)
       and then Fits (B2'Length, A2, Be16_Size)
       and then Be16 (B1, A1) = Be16 (B2, A2),
     Post => Same (B1, A1, B2, A2, Be16_Size);

   procedure Be32_Determined (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, A1, Be32_Size)
       and then Fits (B2'Length, A2, Be32_Size)
       and then Be32 (B1, A1) = Be32 (B2, A2),
     Post => Same (B1, A1, B2, A2, Be32_Size);

   procedure Oid_Determined (Value : U32; Wide : Boolean; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then A1 >= 0 and then A2 >= 0
       and then Oid_Encodes (Value, Wide, B1, A1)
       and then Oid_Encodes (Value, Wide, B2, A2),
     Post => Same (B1, A1, B2, A2, Oid_Len (Wide));

   procedure Items_Determined
     (Items : Item_Array; First : Big; Count : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   with
     Pre  => Items'First = 0 and then B1'First = 0 and then B2'First = 0 and then First >= 0
       and then Count in 0 .. Max_Items and then First + Count <= Items'Length
       and then A1 in 0 .. B1'Length and then A2 in 0 .. B2'Length
       and then Items_Encode (Items, First, Count, B1, A1) and then Items_Encode (Items, First, Count, B2, A2),
     Post => Fits (B1'Length, A1, Items_Size (Items, First, Count))
       and then Fits (B2'Length, A2, Items_Size (Items, First, Count))
       and then Same (B1, A1, B2, A2, Items_Size (Items, First, Count)),
     Subprogram_Variant => (Decreases => Count);

   procedure Record_Determined
     (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   with
     Pre  => Items'First = 0 and then Pool'First = 0 and then B1'First = 0 and then B2'First = 0
       and then Encodes (Rec, Items, Pool, B1, A1) and then Encodes (Rec, Items, Pool, B2, A2),
     Post => Fits (B1'Length, A1, Size (Rec, Items)) and then Fits (B2'Length, A2, Size (Rec, Items))
       and then Same (B1, A1, B2, A2, Size (Rec, Items));

end Lw.Heap_Lemmas;
