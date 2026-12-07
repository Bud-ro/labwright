package body Lw.Heap_Stream_Lemmas is

   procedure Same_Part (B1 : Byte_Array; B2 : Byte_Array; Base : Big; Len : Big; Offset : Big; N : Big) is
      pragma Unreferenced (Len);
   begin
      pragma Assert (for all X in 0 .. N - 1 => B1 (Base + (Offset + X)) = B2 (Base + (Offset + X)));
   end Same_Part;

   procedure Length_Bytes
     (Has_Length : Boolean; Length_Dev : Span; Pool : Byte_Array; B1 : Byte_Array; B2 : Byte_Array; Base : Big; Len : Big)
   is
      pragma Unreferenced (Length_Dev, Pool, Len);
   begin
      pragma Assert (for all X in Big range 0 .. Length_Word - 1 => B1 (Base + X) = B2 (Base + X));
      pragma Assert (B1 (Base) = B2 (Base) and then B1 (Base + 1) = B2 (Base + 1) and then B1 (Base + 2) = B2 (Base + 2)
                     and then B1 (Base + 3) = B2 (Base + 3));
      if not Has_Length then
         pragma Assert (Be32 (B2, Base) = Be32 (B1, Base));
      end if;
   end Length_Bytes;

   procedure Kept_Same (Before : Byte_Array; After : Byte_Array; From : Big; To : Big; Lo : Big; N : Big) is
      pragma Unreferenced (Before, After, To);
   begin
      pragma Assert (for all X in 0 .. N - 1 => Lo + X < From);
   end Kept_Same;

   procedure Kept_Join (B1 : Byte_Array; B2 : Byte_Array; B3 : Byte_Array; From : Big; Mid : Big; To : Big) is
      pragma Unreferenced (B1, B2, B3, From, Mid, To);
   begin
      null;
   end Kept_Join;

   procedure Items_Bytes (Items : Item_Array; First : Big; Count : Big; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big) is
      Head : Big;
   begin
      if Count = 0 then
         return;
      end if;
      Head := Items_Size (Items, First, Count - 1);
      pragma Assert (Same (B1, At_Offset, B2, At_Offset, Head));
      Items_Bytes (Items, First, Count - 1, B1, B2, At_Offset);
      pragma Assert
        (for all X in 0 .. Item_Size (Items (First + Count - 1)) - 1 =>
           B1 (At_Offset + Head + X) = B2 (At_Offset + Head + X));
      pragma Assert (Item_Encodes (Items (First + Count - 1), B2, At_Offset + Head));
   end Items_Bytes;

   procedure Encodes_Fits (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B : Byte_Array; At_Offset : Big) is
      pragma Unreferenced (Pool);
   begin
      pragma Assert (Is_Shape (Rec.Shape));
      if Shape_Of (Rec.Shape) = List then
         pragma Assert (List_Fits (Rec, Items));
         if not Has (Rec.Form, Short_List) then
            pragma Assert (Items_Encode (Items, Big (Rec.Value), Big (Rec.Extent), B, At_Offset + List_Tag_At));
            pragma Assert
              (Fits (B'Length, At_Offset + List_Tag_At, Items_Size (Items, Big (Rec.Value), Big (Rec.Extent))));
         end if;
      end if;
   end Encodes_Fits;

   procedure Short_Items_Bytes (Rec : Record_Row; Items : Item_Array; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   with
     Pre  => Items'First = 0 and then B1'First = 0 and then B2'First = 0 and then List_Fits (Rec, Items)
       and then At_Offset >= 0
       and then Fits (B1'Length, At_Offset, List_Items_At + Short_Item_Len * Big (Rec.Extent))
       and then Fits (B2'Length, At_Offset, List_Items_At + Short_Item_Len * Big (Rec.Extent))
       and then Same (B1, At_Offset, B2, At_Offset, List_Items_At + Short_Item_Len * Big (Rec.Extent))
       and then Short_Items_Encode (Rec, Items, B1, At_Offset),
     Post => Short_Items_Encode (Rec, Items, B2, At_Offset)
   is
   begin
      pragma Assert
        (for all I in 0 .. Big (Rec.Extent) - 1 =>
           B2 (At_Offset + List_Items_At + Short_Item_Len * I) = B1 (At_Offset + List_Items_At + Short_Item_Len * I)
           and then B2 (At_Offset + List_Items_At + Short_Item_Len * I + 1)
                    = B1 (At_Offset + List_Items_At + Short_Item_Len * I + 1));
      pragma Assert
        (for all I in 0 .. Big (Rec.Extent) - 1 =>
           Be16 (B2, At_Offset + List_Items_At + Short_Item_Len * I)
           = Be16 (B1, At_Offset + List_Items_At + Short_Item_Len * I));
   end Short_Items_Bytes;

   procedure Encodes_Bytes (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   is
      N : Big;
   begin
      Encodes_Fits (Rec, Items, Pool, B1, At_Offset);
      N := Size_Of (Rec, Items);
      pragma Assert (Size (Rec, Items) = N);
      pragma Assert (Same (B1, At_Offset, B2, At_Offset, N));
      pragma Assert (for all X in 0 .. N - 1 => B1 (At_Offset + X) = B2 (At_Offset + X));
      pragma Assert (B1 (At_Offset + 0) = B2 (At_Offset + 0) and then B1 (At_Offset + 1) = B2 (At_Offset + 1));
      pragma Assert (B2 (At_Offset) = B1 (At_Offset) and then B2 (At_Offset + 1) = B1 (At_Offset + 1));
      case Shape_Of (Rec.Shape) is
         when Object =>
            pragma Assert (Object_Encodes (Rec, B2, At_Offset));
         when List =>
            if Has (Rec.Form, Short_List) then
               Short_Items_Bytes (Rec, Items, B1, B2, At_Offset);
               pragma Assert (Short_Items_Encode (Rec, Items, B2, At_Offset));
            else
               Same_Part (B1, B2, At_Offset, N, List_Tag_At, N - List_Tag_At);
               Items_Bytes (Items, Big (Rec.Value), Big (Rec.Extent), B1, B2, At_Offset + List_Tag_At);
            end if;
            pragma Assert (List_Encodes (Rec, Items, B2, At_Offset));
         when Number =>
            pragma Assert (Number_Encodes (Rec, B2, At_Offset));
         when Counted =>
            Same_Part (B1, B2, At_Offset, N, Counted_Head_Len (Rec), Big (Rec.Extent));
            pragma Assert
              (for all X in 0 .. Big (Rec.Extent) - 1 =>
                 B2 (At_Offset + Counted_Head_Len (Rec) + X) = Pool (Big (Rec.Value) + X));
            pragma Assert (Payload_Encodes (Rec, Pool, B2, At_Offset));
            pragma Assert (Counted_Encodes (Rec, Pool, B2, At_Offset));
         when Reference =>
            pragma Assert (Reference_Encodes (Rec, B2, At_Offset));
         when Token =>
            pragma Assert (Token_Encodes (Rec, B2, At_Offset));
      end case;
   end Encodes_Bytes;

   procedure Pops_Bytes
     (Records : Record_Array; First : Big; J : Big; K : Big; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   is
   begin
      if J < First or else Live (Records (J), K) then
         return;
      end if;
      if Closes (Records (J)) then
         pragma Assert (B2 (At_Offset) = B1 (At_Offset) and then B2 (At_Offset + 1) = B1 (At_Offset + 1));
         pragma Assert
           (Same (B1, At_Offset + Pair_Len, B2, At_Offset + Pair_Len, Pops_Len (Records, First, Up (Records, First, J), K)));
         Pops_Bytes (Records, First, Up (Records, First, J), K, B1, B2, At_Offset + Pair_Len);
      else
         Pops_Bytes (Records, First, Up (Records, First, J), K, B1, B2, At_Offset);
      end if;
   end Pops_Bytes;

   procedure Upto_Bytes
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B1 : Byte_Array; B2 : Byte_Array;
      Base : Big)
   is
      Prior : Big;
      Pops  : Big;
      At_Rec : Big;
   begin
      if I <= First then
         return;
      end if;
      Prior := Before (Records, First, Items, I - 1);
      Pops := Pops_Len (Records, First, I - 2, I - 1);
      At_Rec := Rec_At (Records, First, Items, I - 1);
      pragma Assert (At_Rec = Prior + Pops);
      pragma Assert (Before (Records, First, Items, I) = At_Rec + Size_Of (Records (I - 1), Items));
      Same_Part (B1, B2, Base, Before (Records, First, Items, I), 0, Prior);
      Upto_Bytes (Records, First, Items, Pool, I - 1, B1, B2, Base);
      Same_Part (B1, B2, Base, Before (Records, First, Items, I), Prior, Pops);
      Pops_Bytes (Records, First, I - 2, I - 1, B1, B2, Base + Prior);
      Same_Part (B1, B2, Base, Before (Records, First, Items, I), At_Rec, Size_Of (Records (I - 1), Items));
      Encodes_Bytes (Records (I - 1), Items, Pool, B1, B2, Base + At_Rec);
   end Upto_Bytes;

end Lw.Heap_Stream_Lemmas;
