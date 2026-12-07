package body Lw.Heap_Complete is

   procedure Pops_Pending (Records : Record_Array; First : Big; J : Big; K : Big) is
   begin
      if J < First or else Live (Records (J), K) then
         return;
      end if;
      Pops_Pending (Records, First, Up (Records, First, J), K);
      pragma Assert (Inner (Records, First, J, K) = Inner (Records, First, Up (Records, First, J), K));
   end Pops_Pending;

   procedure Top_Pending (Records : Record_Array; First : Big; I : Big) is
      pragma Unreferenced (First);
   begin
      if not Opens (Records (I).Shape) then
         pragma Assert (Close_Len (Records (I)) = 0);
      end if;
   end Top_Pending;

   procedure Pops_Top (Records : Record_Array; First : Big; I : Big) is
   begin
      if I - 1 < First or else Opens (Records (I - 1).Shape) then
         return;
      end if;
      pragma Assert (not Live (Records (I - 1), I));
      pragma Assert (Top (Records, First, I - 1) = Up (Records, First, I - 1));
   end Pops_Top;

   procedure Before_Sum (Records : Record_Array; First : Big; Items : Item_Array; I : Big) is
      Prior : Big;
      Pops  : Big;
   begin
      if I <= First then
         return;
      end if;
      Prior := Before (Records, First, Items, I - 1);
      Pops := Pops_Len (Records, First, I - 2, I - 1);
      pragma Assert (Prior + Pops + Size_Of (Records (I - 1), Items) = Before (Records, First, Items, I));
      Before_Sum (Records, First, Items, I - 1);
      Pops_Top (Records, First, I - 1);
      Pops_Pending (Records, First, Top (Records, First, I - 2), I - 1);
      Top_Pending (Records, First, I - 1);
      pragma Assert (Inner (Records, First, I - 2, I - 1) = Up (Records, First, I - 1));
      pragma Assert
        (Sum (Records, First, Items, I - 1) + Size_Of (Records (I - 1), Items) + Close_Len (Records (I - 1))
         = Before (Records, First, Items, I) + Pending (Records, First, Top (Records, First, I - 1)) - Length_Word);
   end Before_Sum;

   procedure Tail_Sum (Records : Record_Array; First : Big; Items : Item_Array; Last : Big) is
   begin
      pragma Assert
        (Before (Records, First, Items, Last) + Pops_Len (Records, First, Last - 1, Last)
         = Tail_At (Records, First, Items, Last));
      Before_Sum (Records, First, Items, Last);
      Pops_Top (Records, First, Last);
      Pops_Pending (Records, First, Top (Records, First, Last - 1), Last);
   end Tail_Sum;

   procedure Upto_Shaped
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B : Byte_Array; Base : Big)
   is
   begin
      if I <= First then
         return;
      end if;
      Upto_Shaped (Records, First, Items, Pool, I - 1, B, Base);
      pragma Assert (Encodes (Records (I - 1), Items, Pool, B, Base + Rec_At (Records, First, Items, I - 1)));
      pragma Assert (Rec_Shaped (Records (I - 1), Items));
   end Upto_Shaped;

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
   is
      pragma Unreferenced (Has_Length, Length_Dev, Tail, Len);
   begin
      Upto_Shaped (Records, First, Items, Pool, Last, B, Base);
      Tail_Sum (Records, First, Items, Last);
   end Encoded_Len;

   procedure Items_Valid_Of (Items : Item_Array; First : Big; Count : Big; B : Byte_Array; At_Offset : Big) is
   begin
      if Count = 0 then
         return;
      end if;
      Items_Valid_Of (Items, First, Count - 1, B, At_Offset);
      pragma Assert (Item_Valid (Items (First + Count - 1)));
   end Items_Valid_Of;

   procedure Items_Size_Mono (Items : Item_Array; First : Big; C1 : Big; C2 : Big) is
   begin
      if C1 = C2 then
         return;
      end if;
      Items_Size_Mono (Items, First, C1, C2 - 1);
   end Items_Size_Mono;

   procedure Upto_Writable
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B : Byte_Array; Base : Big)
   is
      Rec : Record_Row;
      At_Rec : Big;
   begin
      if I <= First then
         return;
      end if;
      Upto_Writable (Records, First, Items, Pool, I - 1, B, Base);
      Rec := Records (I - 1);
      At_Rec := Base + Rec_At (Records, First, Items, I - 1);
      pragma Assert (Encodes (Rec, Items, Pool, B, At_Rec));
      if Shape_Of (Rec.Shape) = List and then not Has (Rec.Form, Short_List) then
         pragma Assert (List_Encodes (Rec, Items, B, At_Rec));
         Items_Valid_Of (Items, Big (Rec.Value), Big (Rec.Extent), B, At_Rec + List_Tag_At);
      end if;
      pragma Assert (Rec_Writable (Rec, Items, Pool));
   end Upto_Writable;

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
   is
      pragma Unreferenced (Has_Length, Length_Dev, Tail, Len);
   begin
      Upto_Writable (Records, First, Items, Pool, Last, B, Base);
   end Encodes_Writable;

   procedure Before_Mono (Records : Record_Array; First : Big; Items : Item_Array; I : Big; J : Big) is
   begin
      if I = J or else J <= First then
         return;
      end if;
      Before_Mono (Records, First, Items, I, J - 1);
      pragma Assert (Rec_At (Records, First, Items, J - 1) <= Before (Records, First, Items, J));
      pragma Assert (Before (Records, First, Items, J - 1) <= Rec_At (Records, First, Items, J - 1));
   end Before_Mono;

end Lw.Heap_Complete;
