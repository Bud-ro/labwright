with Lw.Rows;        use Lw.Rows;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;   use Lw.Heap_Spec;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Complete with
  Pure,
  Ghost,
  Always_Terminates
is

   function Close_Len (Rec : Record_Row) return Big is (if Closes (Rec) then Pair_Len else 0);

   function Pending (Records : Record_Array; First : Big; T : Big) return Big is
     (if T < First then 0 else Close_Len (Records (T)) + Pending (Records, First, Up (Records, First, T)))
   with
     Pre                => Records'First = 0 and then Row_Ok (Records, First, T),
     Post               => Pending'Result in 0 .. Pair_Len * (T - First + 1),
     Subprogram_Variant => (Decreases => T);

   function Sum (Records : Record_Array; First : Big; Items : Item_Array; I : Big) return Big is
     (if I <= First then 0
      else Clamp (Sum (Records, First, Items, I - 1) + Size_Of (Records (I - 1), Items) + Close_Len (Records (I - 1))))
   with
     Pre                => Records'First = 0 and then Items'First = 0 and then First >= 0
       and then I in First .. Records'Length,
     Post               => Sum'Result in 0 .. Cap,
     Subprogram_Variant => (Decreases => I);

   procedure Pops_Pending (Records : Record_Array; First : Big; J : Big; K : Big) with
     Pre                => Records'First = 0 and then Row_Ok (Records, First, J),
     Post               => Pops_Len (Records, First, J, K) + Pending (Records, First, Inner (Records, First, J, K))
                           = Pending (Records, First, J),
     Subprogram_Variant => (Decreases => J);

   procedure Top_Pending (Records : Record_Array; First : Big; I : Big) with
     Pre  => Records'First = 0 and then First >= 0 and then I in First .. Records'Length - 1,
     Post => Pending (Records, First, Top (Records, First, I))
             = Close_Len (Records (I)) + Pending (Records, First, Up (Records, First, I));

   procedure Pops_Top (Records : Record_Array; First : Big; I : Big) with
     Pre  => Records'First = 0 and then First >= 0 and then I in First .. Records'Length,
     Post => Pops_Len (Records, First, I - 1, I) = Pops_Len (Records, First, Top (Records, First, I - 1), I)
       and then Inner (Records, First, I - 1, I) = Inner (Records, First, Top (Records, First, I - 1), I);

   procedure Before_Sum (Records : Record_Array; First : Big; Items : Item_Array; I : Big) with
     Pre                => Records'First = 0 and then Items'First = 0 and then First >= 0
       and then I in First .. Records'Length
       and then Before (Records, First, Items, I) <= U32_Last,
     Post               => Before (Records, First, Items, I) + Pending (Records, First, Top (Records, First, I - 1))
                           = Length_Word + Sum (Records, First, Items, I),
     Subprogram_Variant => (Decreases => I);

   procedure Tail_Sum (Records : Record_Array; First : Big; Items : Item_Array; Last : Big) with
     Pre  => Records'First = 0 and then Items'First = 0 and then First >= 0 and then Last in First .. Records'Length
       and then Tail_At (Records, First, Items, Last) <= U32_Last
       and then Inner (Records, First, Last - 1, Last) = First - 1,
     Post => Tail_At (Records, First, Items, Last) = Length_Word + Sum (Records, First, Items, Last);

   function Rec_Shaped (Rec : Record_Row; Items : Item_Array) return Boolean is
     (Items'First = 0 and then Is_Shape (Rec.Shape)
       and then (if Shape_Of (Rec.Shape) = List then List_Fits (Rec, Items)));

   function Shaped (Records : Record_Array; First : Big; Count : Big; Items : Item_Array) return Boolean is
     (Records'First = 0 and then Items'First = 0 and then First >= 0 and then Count >= 0
       and then First <= Records'Length - Count
      and then (for all I in First .. First + Count - 1 => Rec_Shaped (Records (I), Items)));

   procedure Upto_Shaped
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B : Byte_Array; Base : Big)
   with
     Pre                => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then First >= 0 and then I in First .. Records'Length and then Base in 0 .. Cap
       and then Upto (Records, First, Items, Pool, I, B, Base),
     Post               => Shaped (Records, First, I - First, Items),
     Subprogram_Variant => (Decreases => I);

   procedure Encoded_Len
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B          : Byte_Array;
      Base       : Big;
      Len        : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B, Base, Len),
     Post => Shaped (Records, First, Last - First, Items)
       and then Len = Length_Word + Big (Tail.Len) + Sum (Records, First, Items, Last);

   function Item_Valid (Item : Item_Row) return Boolean is
     (Item.Kind = Code (Number_Item) or else Item.Kind = Code (Number_Fa_Item) or else Item.Kind = Code (Oid_Item)
      or else Item.Kind = Code (Wide_Oid_Item));

   function Items_Valid (Items : Item_Array; First : Big; Count : Big) return Boolean is
     (Items'First = 0 and then (for all I in First .. First + Count - 1 => Item_Valid (Items (I))))
   with Pre => First in 0 .. U32_Last and then Count in 0 .. U32_Last and then First + Count <= Items'Length;

   function Rec_Writable (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array) return Boolean is
     (Items'First = 0 and then Pool'First = 0 and then Rec_Shaped (Rec, Items)
      and then
        (case Shape_Of (Rec.Shape) is
           when List => Has (Rec.Form, Short_List) or else Items_Valid (Items, Big (Rec.Value), Big (Rec.Extent)),
           when Number => Rec.Extent <= Max_Number_Width,
           when Counted => Fits (Pool'Length, Big (Rec.Value), Big (Rec.Extent)),
           when others => True));

   function Writable
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      Len        : Big) return Boolean
   is
     (Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then First >= 0
       and then Last in First .. Records'Length and then Len in Length_Word .. U32_Last
      and then (if Has_Length then
                  Big (Length_Dev.Len) = Length_Word and then Fits (Pool'Length, Big (Length_Dev.First), Length_Word))
      and then (for all I in First .. Last - 1 => Rec_Writable (Records (I), Items, Pool))
      and then Inner (Records, First, Last - 1, Last) = First - 1
      and then Tail_At (Records, First, Items, Last) + Big (Tail.Len) = Len
      and then Fits (Pool'Length, Big (Tail.First), Big (Tail.Len)));

   procedure Items_Valid_Of (Items : Item_Array; First : Big; Count : Big; B : Byte_Array; At_Offset : Big) with
     Pre                => Items'First = 0 and then First >= 0 and then Count in 0 .. Max_Items
       and then First + Count <= Items'Length
       and then At_Offset in 0 .. 2 * U32_Last and then Items_Encode (Items, First, Count, B, At_Offset),
     Post               => Items_Valid (Items, First, Count),
     Subprogram_Variant => (Decreases => Count);

   procedure Items_Size_Mono (Items : Item_Array; First : Big; C1 : Big; C2 : Big) with
     Pre                => Items'First = 0 and then First >= 0 and then C2 in 0 .. Max_Items and then C1 in 0 .. C2
       and then First + C2 <= Items'Length,
     Post               => Items_Size (Items, First, C1) <= Items_Size (Items, First, C2),
     Subprogram_Variant => (Decreases => C2);

   procedure Upto_Writable
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B : Byte_Array; Base : Big)
   with
     Pre                => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then First >= 0 and then I in First .. Records'Length and then Base in 0 .. Cap
       and then Upto (Records, First, Items, Pool, I, B, Base),
     Post               => (for all J in First .. I - 1 => Rec_Writable (Records (J), Items, Pool)),
     Subprogram_Variant => (Decreases => I);

   procedure Encodes_Writable
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B          : Byte_Array;
      Base       : Big;
      Len        : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B, Base, Len),
     Post => Writable (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, Len);

   procedure Before_Mono (Records : Record_Array; First : Big; Items : Item_Array; I : Big; J : Big) with
     Pre                => Records'First = 0 and then Items'First = 0 and then First >= 0
       and then J in First .. Records'Length and then I in First .. J,
     Post               => Before (Records, First, Items, I) <= Before (Records, First, Items, J)
       and then (if I < J then Rec_At (Records, First, Items, I) <= Before (Records, First, Items, J)),
     Subprogram_Variant => (Decreases => J);

end Lw.Heap_Complete;
