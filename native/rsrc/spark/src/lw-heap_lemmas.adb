package body Lw.Heap_Lemmas is

   procedure Be16_Determined (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big) is
   begin
      pragma Assert (B1 (A1) = High_Byte (Be16 (B1, A1)) and then B2 (A2) = High_Byte (Be16 (B2, A2)));
      pragma Assert (B1 (A1 + 1) = Low_Byte (Be16 (B1, A1)) and then B2 (A2 + 1) = Low_Byte (Be16 (B2, A2)));
   end Be16_Determined;

   procedure Be32_Determined (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big) is
      V : constant U32 := Be32 (B1, A1);
   begin
      pragma Assert (B1 (A1) = Byte_Of (V, 24) and then B2 (A2) = Byte_Of (V, 24));
      pragma Assert (B1 (A1 + 1) = Byte_Of (V, 16) and then B2 (A2 + 1) = Byte_Of (V, 16));
      pragma Assert (B1 (A1 + 2) = Byte_Of (V, 8) and then B2 (A2 + 2) = Byte_Of (V, 8));
      pragma Assert (B1 (A1 + 3) = Byte_Of (V, 0) and then B2 (A2 + 3) = Byte_Of (V, 0));
   end Be32_Determined;

   procedure Oid_Determined (Value : U32; Wide : Boolean; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big) is
   begin
      pragma Assert (Oid_Encodes (Value, Wide, B1, A1));
      if Wide then
         Be32_Determined (B1, A1 + Wide_Escape_Len, B2, A2 + Wide_Escape_Len);
         pragma Assert (B1 (A1) = B2 (A2) and then B1 (A1 + 1) = B2 (A2 + 1));
      else
         Be16_Determined (B1, A1, B2, A2);
      end if;
   end Oid_Determined;

   procedure Join (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; N : Big; M : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then N in 0 .. 2 * U32_Last and then M in 0 .. 2 * U32_Last
       and then Fits (B1'Length, A1, N + M) and then Fits (B2'Length, A2, N + M)
       and then Same (B1, A1, B2, A2, N) and then Same (B1, A1 + N, B2, A2 + N, M),
     Post => Same (B1, A1, B2, A2, N + M)
   is
   begin
      pragma Assert (for all K in 0 .. N + M - 1 => (if K >= N then B1 (A1 + N + (K - N)) = B2 (A2 + N + (K - N))));
   end Join;

   procedure Items_Determined
     (Items : Item_Array; First : Big; Count : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   is
      Before : Big;
      Item   : Item_Row;
   begin
      if Count = 0 then
         return;
      end if;
      Items_Determined (Items, First, Count - 1, B1, A1, B2, A2);
      Before := Items_Size (Items, First, Count - 1);
      Item := Items (First + Count - 1);
      pragma Assert (Item_Encodes (Item, B1, A1 + Before) and then Item_Encodes (Item, B2, A2 + Before));
      pragma Assert (B1 (A1 + Before) = B2 (A2 + Before));
      if Item.Kind = Code (Number_Item) or else Item.Kind = Code (Number_Fa_Item) then
         Be16_Determined (B1, A1 + Before + 1, B2, A2 + Before + 1);
      else
         Oid_Determined (Item.Value, Item.Kind = Code (Wide_Oid_Item), B1, A1 + Before + 1, B2, A2 + Before + 1);
      end if;
      Join (B1, A1 + Before, B2, A2 + Before, 1, Item_Size (Item) - 1);
      Join (B1, A1, B2, A2, Before, Item_Size (Item));
   end Items_Determined;

   procedure Head_Join (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; N : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then N >= 0 and then Fits (B1'Length, A1, N)
       and then Fits (B2'Length, A2, N)
       and then (for all K in 0 .. N - 1 => B1 (A1 + K) = B2 (A2 + K)),
     Post => Same (B1, A1, B2, A2, N)
   is
   begin
      null;
   end Head_Join;

   procedure Record_Determined
     (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   is
      Wide : constant Boolean := Is_Wide (Rec.Value, Rec.Form);
      Head : Big;
   begin
      pragma Assert (Encodes (Rec, Items, Pool, B1, A1));
      pragma Assert (A1 in 0 .. U32_Last and then A2 in 0 .. U32_Last);
      case Shape_Of (Rec.Shape) is
         when Object =>
            Be16_Determined (B1, A1 + Object_Class_At, B2, A2 + Object_Class_At);
            Oid_Determined (Rec.Value, Wide, B1, A1 + Object_Oid_At, B2, A2 + Object_Oid_At);
            Head_Join (B1, A1, B2, A2, Object_Oid_At);
            Join (B1, A1, B2, A2, Object_Oid_At, Oid_Len (Wide));
         when List =>
            Head_Join (B1, A1, B2, A2, List_Tag_At);
            if Has (Rec.Form, Short_List) then
               pragma Assert (B1 (A1 + List_Tag_At) = B2 (A2 + List_Tag_At));
               for I in 0 .. Big (Rec.Extent) - 1 loop
                  pragma Assert
                    (Be16 (B1, A1 + List_Items_At + Short_Item_Len * I)
                     = U16 (Items (Big (Rec.Value) + I).Value mod U16_Modulus));
                  pragma Assert
                    (Be16 (B2, A2 + List_Items_At + Short_Item_Len * I)
                     = U16 (Items (Big (Rec.Value) + I).Value mod U16_Modulus));
                  Be16_Determined
                    (B1, A1 + List_Items_At + Short_Item_Len * I, B2, A2 + List_Items_At + Short_Item_Len * I);
                  pragma Assert (B1 (A1 + List_Items_At + Short_Item_Len * I) = B2 (A2 + List_Items_At + Short_Item_Len * I));
                  pragma Assert
                    (B1 (A1 + List_Items_At + Short_Item_Len * I + 1) = B2 (A2 + List_Items_At + Short_Item_Len * I + 1));
                  pragma Loop_Invariant
                    (for all K in 0 .. List_Items_At + Short_Item_Len * (I + 1) - 1 => B1 (A1 + K) = B2 (A2 + K));
               end loop;
               Head_Join (B1, A1, B2, A2, List_Items_At + Short_Item_Len * Big (Rec.Extent));
               pragma Assert (Size (Rec, Items) = List_Items_At + Short_Item_Len * Big (Rec.Extent));
            else
               Items_Determined (Items, Big (Rec.Value), Big (Rec.Extent), B1, A1 + List_Tag_At, B2, A2 + List_Tag_At);
               Join (B1, A1, B2, A2, List_Tag_At, Items_Size (Items, Big (Rec.Value), Big (Rec.Extent)));
               pragma Assert (Size (Rec, Items) = List_Tag_At + Items_Size (Items, Big (Rec.Value), Big (Rec.Extent)));
            end if;
         when Number =>
            Head_Join (B1, A1, B2, A2, Pair_Len + Big (Rec.Extent));
         when Counted =>
            Head := Counted_Head_Len (Rec);
            case Length_Width_Of (Rec) is
               when Byte_Width =>
                  null;
               when Half_Width =>
                  Be16_Determined (B1, A1 + Counted_Head, B2, A2 + Counted_Head);
               when Word_Width =>
                  Be32_Determined (B1, A1 + Counted_Head, B2, A2 + Counted_Head);
            end case;
            Head_Join (B1, A1, B2, A2, Head);
            pragma Assert (Same (B1, A1 + Head, B2, A2 + Head, Big (Rec.Extent)));
            Join (B1, A1, B2, A2, Head, Big (Rec.Extent));
         when Reference =>
            Oid_Determined (Rec.Value, Wide, B1, A1 + Reference_Oid_At, B2, A2 + Reference_Oid_At);
            Head_Join (B1, A1, B2, A2, Reference_Oid_At);
            Join (B1, A1, B2, A2, Reference_Oid_At, Oid_Len (Wide));
         when Token =>
            Head_Join (B1, A1, B2, A2, Pair_Len);
      end case;
   end Record_Determined;

end Lw.Heap_Lemmas;
